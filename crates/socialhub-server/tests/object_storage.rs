//! Object-store adapter against a real S3 endpoint (Garage in E2B; set SOCIALHUB_S3_* to aim it at
//! another endpoint, e.g. a Hetzner bucket: `SOCIALHUB_S3_REGION=fsn1 cargo test --test object_storage`).
use socialhub_server::{state::Settings, storage::ObjectStore};

#[tokio::test]
async fn put_get_overwrite_delete_round_trip() {
    // Defaults are the local Garage; SOCIALHUB_S3_* aim the test at another endpoint.
    let mut settings = Settings::default();
    let env = |k: &str| std::env::var(format!("SOCIALHUB_S3_{k}")).ok();
    if let Some(v) = env("ENDPOINT") {
        settings.s3_endpoint = v;
    }
    if let Some(v) = env("ACCESS_KEY") {
        settings.s3_access_key = v;
    }
    if let Some(v) = env("SECRET_KEY") {
        settings.s3_secret_key = v;
    }
    if let Some(v) = env("REGION") {
        settings.s3_region = v;
    }
    if let Some(v) = env("ADDRESSING") {
        settings.s3_addressing = v;
    }
    settings.s3_bucket = format!("socialhub-os-{}", uuid::Uuid::new_v4().simple());
    let store = ObjectStore::new(&settings).unwrap();
    store.initialize().await.unwrap();
    let blob: Vec<u8> = (0..3_000_000u32).map(|i| (i % 251) as u8).collect();
    store.put("round/trip-1", &blob).await.unwrap();
    assert_eq!(store.get("round/trip-1").await.unwrap(), blob);
    store.put("round/trip-1", b"small").await.unwrap();
    assert_eq!(store.get("round/trip-1").await.unwrap(), b"small");
    store.delete("round/trip-1").await.unwrap();
    assert!(store.get("round/trip-1").await.is_err());
    store.delete_bucket().await.unwrap();
}
