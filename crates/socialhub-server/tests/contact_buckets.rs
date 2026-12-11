mod common;
use anyhow::Result;
use common::*;
use sha2::{Digest, Sha256};
use socialhub_client_core::contact_discovery::{
    phone_input, AnonymousBucketTransport, PlainBucketLookup,
};
use socialhub_crypto::{
    contact_buckets::{
        append_bucket, lookup_indices, prefix, LookupPermit, OpaqueEntry, ENTRY_BYTES,
        REQUEST_BYTES,
    },
    contact_discovery::{
        BlindedHandle, Digest32, DiscoveryKey, PermitKeySchedule, ACCOUNT_BOX_BYTES,
    },
};
use std::time::Instant;

const HANDLE_SEED: [u8; 32] = [41; 32];
const PERMIT_SEED: [u8; 32] = [86; 32];

fn opaque_snapshot(size: usize, bits: u8, chosen: OpaqueEntry) -> tempfile::NamedTempFile {
    let mut groups = vec![vec![]; 1 << bits];
    for number in 0..size - 1 {
        let digest: Digest32 = Sha256::digest(number.to_be_bytes()).into();
        let index = prefix(&digest, bits).unwrap();
        let mut account_box = [0; ACCOUNT_BOX_BYTES];
        account_box[..32].copy_from_slice(&Sha256::digest(digest));
        account_box[32..].copy_from_slice(&digest[..12]);
        groups[usize::from(index)].push(OpaqueEntry {
            digest,
            account_box,
        });
    }
    groups[usize::from(prefix(&chosen.digest, bits).unwrap())].push(chosen);
    let mut snapshot = vec![bits];
    for group in &mut groups {
        group.sort_unstable_by_key(|entry| entry.digest);
        let mut bytes = Vec::with_capacity(group.len() * ENTRY_BYTES);
        for entry in group {
            bytes.extend_from_slice(&entry.to_bytes());
        }
        append_bucket(&mut snapshot, &bytes).unwrap();
    }
    let file = tempfile::NamedTempFile::new().unwrap();
    std::fs::write(file.path(), snapshot).unwrap();
    file
}

fn start(snapshot: &tempfile::NamedTempFile) -> System {
    System::configured(|s| {
        s.contact_discovery_seed = Some(hex::encode(HANDLE_SEED));
        s.contact_discovery_permit_seed = Some(hex::encode(PERMIT_SEED));
        s.contact_discovery_snapshot = Some(snapshot.path().display().to_string());
    })
}

struct AnonymousHttp {
    url: String,
    client: reqwest::blocking::Client,
}

impl AnonymousHttp {
    fn new(base: &str) -> Self {
        Self {
            url: format!("{base}/contact-discovery/buckets"),
            client: reqwest::blocking::Client::builder()
                .redirect(reqwest::redirect::Policy::none())
                .timeout(std::time::Duration::from_secs(20))
                .build()
                .unwrap(),
        }
    }

    fn send(&self, request: [u8; REQUEST_BYTES]) -> reqwest::blocking::Response {
        self.client
            .post(&self.url)
            .body(request.to_vec())
            .send()
            .unwrap()
    }
}

impl AnonymousBucketTransport for AnonymousHttp {
    fn lookup(&mut self, request: [u8; REQUEST_BYTES]) -> Result<Vec<u8>> {
        let response = self.send(request).error_for_status()?;
        assert_eq!(response.headers()["Cache-Control"], "no-store");
        Ok(response.bytes()?.to_vec())
    }
}

fn current_epoch(system: &System) -> u64 {
    let body: serde_json::Value =
        reqwest::blocking::get(format!("{}/contact-discovery/bucket-info", system.base))
            .unwrap()
            .error_for_status()
            .unwrap()
            .json()
            .unwrap();
    body["permit_epoch"].as_u64().unwrap()
}

#[test]
fn boxes_open_only_on_exact_matches_and_requests_have_no_account_credentials() {
    // Bootstrap a development evaluator so the publisher gets the box key by blinding.
    let issuer = System::configured(|s| s.contact_discovery_seed = Some(hex::encode(HANDLE_SEED)));
    let handle_key = DiscoveryKey::from_seed(&HANDLE_SEED).unwrap().public_key();
    let canonical = phone_input("+1 (202) 555-0132").unwrap();
    let mut owner = issuer.user("discoverable", false);
    owner.set_contact_discovery(true).unwrap();
    let owner_id = uuid::Uuid::parse_str(&field(&owner.account, "id")).unwrap();
    let material = owner
        .evaluate_discovery_material(&[&canonical], &handle_key)
        .unwrap()
        .pop()
        .unwrap();
    let boxed = material.seal(owner_id.as_bytes()).unwrap();
    let wrong = owner
        .evaluate_discovery_material(&[&phone_input("+12025550199").unwrap()], &handle_key)
        .unwrap()
        .pop()
        .unwrap();
    assert!(wrong.open(&boxed).is_none());
    let mut changed = boxed;
    changed[19] ^= 1;
    assert!(material.open(&changed).is_none());

    let snapshot = opaque_snapshot(
        10_000,
        2,
        OpaqueEntry {
            digest: material.digest,
            account_box: boxed,
        },
    );
    let server = start(&snapshot);
    let mut viewer = server.user("viewer", false);
    viewer.transport.sent.clear();
    let epoch = current_epoch(&server);
    let schedule = PermitKeySchedule::new(PERMIT_SEED);
    let permit_key = schedule.key(epoch).unwrap().public_key();
    let mut permits = viewer
        .issue_discovery_permits(epoch, &permit_key, 2)
        .unwrap();
    let extra = permits.pop().unwrap();
    let secret_nonce = extra.nonce;
    let transport = AnonymousHttp::new(&server.base);
    let mut service = PlainBucketLookup::new(
        transport,
        2,
        permits,
        viewer.contact_discovery_cover_seed().unwrap(),
    );

    let matched = viewer
        .discover_contact_accounts(
            [("local-anna".to_owned(), canonical.clone())],
            &handle_key,
            2,
            &mut service,
        )
        .unwrap();
    assert_eq!(matched, [("local-anna".to_owned(), owner_id)]);
    assert_eq!(viewer.transport.sent.len(), 2);
    assert!(viewer
        .transport
        .sent
        .iter()
        .all(|body| body.contains("\"blinded\":[")
            && !body.contains("local-anna")
            && !body.contains("12025550132")
            && !body.contains(&socialhub_client_core::encoded(material.digest))
            && !body.contains(&socialhub_client_core::encoded(secret_nonce))));

    let indices = lookup_indices(prefix(&material.digest, 2).unwrap(), 2, &[71; 32]).unwrap();
    let extra = extra.request(indices);
    let http = AnonymousHttp::new(&server.base);
    assert!(!extra
        .windows(material.digest.len())
        .any(|window| window == material.digest));
    assert!(!extra
        .windows(16)
        .any(|window| window == owner_id.as_bytes()));
    let response = http
        .client
        .post(&http.url)
        .header("Authorization", "Bearer synthetic")
        .body(extra.to_vec())
        .send()
        .unwrap();
    assert_eq!(response.status().as_u16(), 422);
    let response = http
        .client
        .post(&http.url)
        .header("Cookie", "test=synthetic")
        .body(extra.to_vec())
        .send()
        .unwrap();
    assert_eq!(response.status().as_u16(), 422);
    assert_eq!(http.send(extra).status().as_u16(), 200);
    assert_eq!(http.send(extra).status().as_u16(), 409);
    assert_eq!(
        http.client
            .post(format!("{}?account=synthetic", http.url))
            .body(extra.to_vec())
            .send()
            .unwrap()
            .status()
            .as_u16(),
        422
    );

    let far_future = epoch + 10;
    let wrong_key = schedule.key(far_future).unwrap().public_key();
    fail(
        viewer.issue_discovery_permits(far_future, &wrong_key, 1),
        "invalid_discovery_permit_epoch",
    );

    // Even when the advertised epoch is accepted, a blinded input targeting a different
    // epoch receives a tag made with the advertised epoch's key.
    let upcoming = epoch + 1;
    let (nonce, input) = LookupPermit::new_input(upcoming);
    let (state, point) = BlindedHandle::new(&input).unwrap();
    let reply = viewer
        .post_json(
            "/contact-discovery/permits",
            serde_json::json!({
                "epoch": epoch,
                "blinded": [socialhub_client_core::encoded(point)]
            }),
        )
        .unwrap();
    let tag = state
        .finish(
            &socialhub_client_core::decoded(&reply[0]["point"]).unwrap(),
            &socialhub_client_core::decoded(&reply[0]["proof"]).unwrap(),
            &permit_key,
        )
        .unwrap();
    server
        .state
        .clock_offset
        .store(3_600, std::sync::atomic::Ordering::Relaxed);
    let trapped = LookupPermit {
        epoch: upcoming,
        nonce,
        tag,
    }
    .request(indices);
    assert_eq!(http.send(trapped).status().as_u16(), 401);
}

#[test]
#[ignore = "isolated HTTP load measurement"]
fn load_large_buckets_at_10k_and_100k() {
    const REQUESTS: usize = 128;
    const WORKERS: usize = 16;
    const ACCOUNTS: usize = 4;
    println!("opt_ins,buckets,min_bucket_entries,requests,concurrency,req_per_second,p95_ms,mean_response_bytes");
    for (size, bits) in [(10_000, 2), (100_000, 5)] {
        let chosen = OpaqueEntry {
            digest: [0; 32],
            account_box: [0; ACCOUNT_BOX_BYTES],
        };
        let snapshot = opaque_snapshot(size, bits, chosen);
        let snapshot_bytes = std::fs::read(snapshot.path()).unwrap();
        let mut rest = &snapshot_bytes[1..];
        let min_bucket = (0..1 << bits)
            .map(|_| {
                socialhub_crypto::contact_buckets::read_bucket(&mut rest)
                    .unwrap()
                    .count()
            })
            .min()
            .unwrap();
        let server = start(&snapshot);
        let epoch = current_epoch(&server);
        let permit_key = PermitKeySchedule::new(PERMIT_SEED)
            .key(epoch)
            .unwrap()
            .public_key();
        let mut permits = Vec::new();
        for index in 0..ACCOUNTS {
            let mut viewer = server.user(&format!("load_client_{index}"), false);
            for _ in 0..REQUESTS / ACCOUNTS / 16 {
                permits.extend(
                    viewer
                        .issue_discovery_permits(epoch, &permit_key, 16)
                        .unwrap(),
                );
            }
        }
        let requests: Vec<_> = permits
            .into_iter()
            .enumerate()
            .map(|(index, permit): (usize, LookupPermit)| {
                permit.request(
                    lookup_indices((index % (1 << bits)) as u16, bits, &[index as u8; 32]).unwrap(),
                )
            })
            .collect();

        let start = Instant::now();
        let mut results: Vec<_> = std::thread::scope(|scope| {
            let workers: Vec<_> = requests
                .chunks(REQUESTS / WORKERS)
                .map(|batch| {
                    let base = &server.base;
                    scope.spawn(move || {
                        let mut http = AnonymousHttp::new(base);
                        batch
                            .iter()
                            .map(|&request| {
                                let time = Instant::now();
                                let response = http.lookup(request).unwrap();
                                let elapsed = time.elapsed();
                                let mut content = response.as_slice();
                                for _ in 0..3 {
                                    assert!(
                                        socialhub_crypto::contact_buckets::read_bucket(
                                            &mut content
                                        )
                                        .unwrap()
                                        .count()
                                            >= 2_000
                                    );
                                }
                                assert!(content.is_empty());
                                (elapsed, response.len())
                            })
                            .collect::<Vec<_>>()
                    })
                })
                .collect();
            workers
                .into_iter()
                .flat_map(|thread| thread.join().unwrap())
                .collect()
        });
        let elapsed = start.elapsed().as_secs_f64();
        results.sort_unstable();
        assert!(results.iter().all(|(_, size)| *size == results[0].1));
        let p95 = results[(REQUESTS * 95).div_ceil(100) - 1].0.as_secs_f64() * 1000.0;
        let mean = results.iter().map(|(_, size)| size).sum::<usize>() / REQUESTS;
        println!(
            "{size},{},{min_bucket},{REQUESTS},{WORKERS},{:.1},{p95:.1},{mean}",
            1 << bits,
            REQUESTS as f64 / elapsed
        );
    }
}
