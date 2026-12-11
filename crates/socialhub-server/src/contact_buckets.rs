//! Credential-free bucket reads. The test snapshot contains only opaque, prebuilt entries.
use crate::{
    error::{ApiError, Result},
    state::AppState,
};
use axum::{
    body::Bytes,
    extract::{DefaultBodyLimit, State},
    http::{header, HeaderMap},
    response::{IntoResponse, Response},
    routing::{get, post},
    Router,
};
use socialhub_crypto::contact_buckets::{
    bucket_count, prefix, read_bucket, validate_indices, LookupPermit, BUCKETS_PER_LOOKUP,
    PERMIT_EPOCH_SECONDS, REQUEST_BYTES,
};
use std::ops::Range;
use subtle::ConstantTimeEq;

pub struct Snapshot {
    bits: u8,
    body: Vec<u8>,
    buckets: Vec<Range<usize>>,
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
            let start = body.len() - tail.len();
            let mut last = None;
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
            }
            buckets.push(start..body.len() - tail.len());
        }
        anyhow::ensure!(tail.is_empty(), "invalid_discovery_snapshot_trailer");
        Ok(Self {
            bits,
            body,
            buckets,
        })
    }

    fn lookup(&self, indices: [u16; BUCKETS_PER_LOOKUP]) -> Vec<u8> {
        let ranges = indices.map(|index| self.buckets[usize::from(index)].clone());
        let mut body = Vec::with_capacity(ranges.iter().map(Range::len).sum());
        for range in ranges {
            body.extend_from_slice(&self.body[range]);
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

fn credentialless(h: &HeaderMap) -> Result<()> {
    for name in [
        "authorization",
        "cookie",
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

async fn info(State(s): State<AppState>, h: HeaderMap) -> Result<Response> {
    credentialless(&h)?;
    let snapshot = s
        .discovery_snapshot
        .as_ref()
        .ok_or_else(ApiError::unavailable)?;
    let issuer = s
        .discovery_permits
        .as_ref()
        .ok_or_else(ApiError::unavailable)?;
    use base64::{engine::general_purpose::STANDARD, Engine};
    let body = axum::Json(serde_json::json!({
        "prefix_bits": snapshot.bits,
        "permit_epoch": epoch(&s),
        "permit_key": STANDARD.encode(issuer.public_key()),
    }));
    Ok(([(header::CACHE_CONTROL, "no-store")], body).into_response())
}

async fn buckets(State(s): State<AppState>, h: HeaderMap, body: Bytes) -> Result<Response> {
    credentialless(&h)?;
    let snapshot = s
        .discovery_snapshot
        .as_ref()
        .ok_or_else(ApiError::unavailable)?;
    let issuer = s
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
    let input = LookupPermit::input(permit.epoch, &permit.nonce);
    let expected = issuer
        .enrolled_digest(&input)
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
    let ttl = PERMIT_EPOCH_SECONDS - now % PERMIT_EPOCH_SECONDS + 5;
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
