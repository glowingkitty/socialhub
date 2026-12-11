//! Credential-free bucket reads. The test snapshot contains only opaque, prebuilt entries.
use crate::{
    error::{ApiError, Result},
    state::AppState,
};
use axum::{
    body::Bytes,
    extract::{DefaultBodyLimit, State},
    http::{header, HeaderMap, Uri},
    response::{IntoResponse, Response},
    routing::{get, post},
    Router,
};
use rand::{rngs::OsRng, RngCore};
use socialhub_crypto::contact_buckets::{
    append_bucket, bucket_count, prefix, read_bucket, validate_indices, LookupPermit, OpaqueEntry,
    BUCKETS_PER_LOOKUP, ENTRY_BYTES, PERMIT_EPOCH_SECONDS, REQUEST_BYTES,
};
use std::collections::BTreeMap;
use subtle::ConstantTimeEq;

pub struct Snapshot {
    bits: u8,
    buckets: Vec<Vec<u8>>,
}

impl Snapshot {
    /// File format is one byte of prefix geometry followed by all buckets in prefix order.
    /// The test snapshot has no owner fields, timestamps or identifying metadata.
    pub fn open(path: &str) -> anyhow::Result<Self> {
        use std::{fs::File, io::Read};
        const MAX_BYTES: usize = 128 * 1024 * 1024;
        let mut body = Vec::new();
        File::open(path)?
            .take(MAX_BYTES as u64 + 1)
            .read_to_end(&mut body)?;
        anyhow::ensure!(body.len() <= MAX_BYTES, "discovery_snapshot_too_large");
        let (&bits, mut tail) = body
            .split_first()
            .ok_or_else(|| anyhow::anyhow!("empty_discovery_snapshot"))?;
        let mut buckets = Vec::new();
        for index in 0..bucket_count(bits)? {
            let mut last = None;
            let mut entries = BTreeMap::new();
            for entry in read_bucket(&mut tail)? {
                anyhow::ensure!(
                    prefix(&entry.digest, bits)? == index,
                    "wrong_discovery_bucket"
                );
                anyhow::ensure!(
                    last.is_none_or(|digest| digest < entry.digest),
                    "duplicate_or_unsorted_digest"
                );
                last = Some(entry.digest);
                entries.insert(entry.digest, entry.account_box);
            }
            buckets.push(entries);
        }
        anyhow::ensure!(tail.is_empty(), "invalid_discovery_snapshot_trailer");
        let padded_count = buckets
            .iter()
            .map(BTreeMap::len)
            .max()
            .unwrap_or_default()
            .next_multiple_of(256);
        let mut encoded = Vec::with_capacity(buckets.len());
        let shift = 16 - bits;
        for (index, mut entries) in buckets.into_iter().enumerate() {
            while entries.len() < padded_count {
                let mut digest = [0; 32];
                OsRng.fill_bytes(&mut digest);
                let random = u16::from_be_bytes([digest[0], digest[1]]) & ((1 << shift) - 1);
                digest[..2].copy_from_slice(&((index as u16) << shift | random).to_be_bytes());
                entries.entry(digest).or_insert_with(|| {
                    let mut account_box =
                        [0; socialhub_crypto::contact_discovery::ACCOUNT_BOX_BYTES];
                    OsRng.fill_bytes(&mut account_box);
                    account_box
                });
            }
            let mut entries_bytes = Vec::with_capacity(padded_count * ENTRY_BYTES);
            for (digest, account_box) in entries {
                entries_bytes.extend_from_slice(
                    &OpaqueEntry {
                        digest,
                        account_box,
                    }
                    .to_bytes(),
                );
            }
            let mut bucket = Vec::with_capacity(entries_bytes.len() + 2);
            append_bucket(&mut bucket, &entries_bytes)?;
            encoded.push(bucket);
        }
        Ok(Self {
            bits,
            buckets: encoded,
        })
    }

    fn lookup(&self, indices: [u16; BUCKETS_PER_LOOKUP]) -> Vec<u8> {
        let mut body = Vec::with_capacity(BUCKETS_PER_LOOKUP * self.buckets[0].len());
        for index in indices {
            body.extend_from_slice(&self.buckets[usize::from(index)]);
        }
        body
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/contact-discovery/bucket-info", get(info))
        .route(
            "/contact-discovery/buckets",
            post(buckets).layer(DefaultBodyLimit::max(REQUEST_BYTES)),
        )
}

fn credentialless(h: &HeaderMap, uri: &Uri) -> Result<()> {
    if uri.query().is_some() {
        return Err(ApiError::invalid("discovery_query_forbidden"));
    }
    for name in [
        "authorization",
        "cookie",
        "referer",
        "x-socialhub-device",
        "x-socialhub-platform",
        "x-socialhub-test-account",
    ] {
        if h.contains_key(name) {
            return Err(ApiError::invalid("discovery_credentials_forbidden"));
        }
    }
    Ok(())
}

pub fn epoch(s: &AppState) -> u64 {
    s.now().timestamp().max(0) as u64 / PERMIT_EPOCH_SECONDS
}

async fn info(State(s): State<AppState>, h: HeaderMap, uri: Uri) -> Result<Response> {
    credentialless(&h, &uri)?;
    let snapshot = s
        .discovery_snapshot
        .as_ref()
        .ok_or_else(ApiError::unavailable)?;
    s.discovery_permits
        .as_ref()
        .ok_or_else(ApiError::unavailable)?;
    let body = axum::Json(serde_json::json!({
        "prefix_bits": snapshot.bits,
        "permit_epoch": epoch(&s),
    }));
    Ok(([(header::CACHE_CONTROL, "no-store")], body).into_response())
}

async fn buckets(
    State(s): State<AppState>,
    h: HeaderMap,
    uri: Uri,
    ip: crate::limits::ClientIp,
    body: Bytes,
) -> Result<Response> {
    credentialless(&h, &uri)?;
    let snapshot = s
        .discovery_snapshot
        .as_ref()
        .ok_or_else(ApiError::unavailable)?;
    let schedule = s
        .discovery_permits
        .as_ref()
        .ok_or_else(ApiError::unavailable)?;
    let (permit, indices) = LookupPermit::parse(
        body.as_ref()
            .try_into()
            .map_err(|_| ApiError::invalid("invalid_discovery_request"))?,
    );
    validate_indices(&indices, snapshot.bits)
        .map_err(|_| ApiError::invalid("invalid_discovery_bucket"))?;
    if epoch(&s) != permit.epoch {
        return Err(ApiError::new(401, "discovery_permit_expired"));
    }
    crate::limits::check_discovery_ingress(&s, &ip).await?;
    let input = LookupPermit::input(permit.epoch, &permit.nonce);
    let expected = schedule
        .key(permit.epoch)
        .and_then(|issuer| issuer.enrolled_digest(&input))
        .map_err(|_| ApiError::new(503, "contact_discovery_unavailable"))?;
    if !bool::from(permit.tag.ct_eq(&expected)) {
        return Err(ApiError::new(401, "invalid_discovery_permit"));
    }
    redeem(&s, permit).await?;
    Ok((
        [
            (header::CONTENT_TYPE, "application/octet-stream"),
            (header::CACHE_CONTROL, "no-store"),
        ],
        snapshot.lookup(indices),
    )
        .into_response())
}

/// Redis retains a replay marker and a site-wide counter until their respective windows close.
/// Neither key includes an account, device, header, address or requested prefix.
async fn redeem(s: &AppState, permit: LookupPermit) -> Result<()> {
    let now = s.now().timestamp().max(0) as u64;
    let retry = 60 - now % 60;
    let ttl = 2 * PERMIT_EPOCH_SECONDS - now % PERMIT_EPOCH_SECONDS;
    let namespace = &s.settings.limits.namespace;
    let spent = format!(
        "socialhub:discovery:{namespace}:spent:{}:{}",
        permit.epoch,
        hex::encode(permit.nonce)
    );
    let minute = format!("socialhub:discovery:{namespace}:global:{}", now / 60);
    let max = s
        .settings
        .limits
        .contact_discovery
        .global
        .minute
        .unwrap_or(20_000);
    let script = redis::Script::new(
        r#"
        if redis.call('EXISTS', KEYS[1]) == 1 then return 1 end
        local units = tonumber(ARGV[3])
        if tonumber(redis.call('GET', KEYS[2]) or '0') + units > tonumber(ARGV[4]) then return 2 end
        redis.call('SET', KEYS[1], '1', 'EX', ARGV[1])
        redis.call('INCRBY', KEYS[2], units)
        redis.call('EXPIRE', KEYS[2], ARGV[2])
        return 0
    "#,
    );
    let outcome: i32 = tokio::time::timeout(std::time::Duration::from_millis(600), async {
        let mut cache = s.cache.get_multiplexed_async_connection().await?;
        script
            .key(spent)
            .key(minute)
            .arg(ttl)
            .arg(retry + 5)
            .arg(BUCKETS_PER_LOOKUP)
            .arg(max)
            .invoke_async(&mut cache)
            .await
    })
    .await
    .ok()
    .and_then(std::result::Result::ok)
    .ok_or_else(|| ApiError::new(503, "contact_discovery_unavailable"))?;
    match outcome {
        0 => Ok(()),
        1 => Err(ApiError::new(409, "discovery_permit_spent")),
        _ => Err(ApiError::new(429, "contact_discovery_rate_limited").retry_after(retry)),
    }
}
