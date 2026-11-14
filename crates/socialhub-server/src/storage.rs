//! S3 Signature V4 path-style adapter. Objects are already ciphertext on arrival.
use crate::{
    error::{ApiError, Result},
    security::hash,
    state::Settings,
};
use hmac::{Hmac, Mac};
use sha2::Sha256;
#[derive(Clone)]
pub struct ObjectStore {
    client: reqwest::Client,
    endpoint: String,
    bucket: String,
    access: String,
    secret: String,
}
impl ObjectStore {
    pub fn new(s: &Settings) -> anyhow::Result<Self> {
        Ok(Self {
            client: reqwest::Client::builder()
                .timeout(std::time::Duration::from_secs(30))
                .build()?,
            endpoint: s.s3_endpoint.trim_end_matches('/').into(),
            bucket: s.s3_bucket.clone(),
            access: s.s3_access_key.clone(),
            secret: s.s3_secret_key.clone(),
        })
    }
    async fn request(
        &self,
        method: reqwest::Method,
        key: Option<&str>,
        body: &[u8],
    ) -> Result<reqwest::Response> {
        let path = format!(
            "/{}{}",
            self.bucket,
            key.map(|k| format!("/{k}")).unwrap_or_default()
        );
        let url = format!("{}{}", self.endpoint, path);
        let parsed =
            url::Url::parse(&url).map_err(|_| ApiError::new(503, "object_storage_unavailable"))?;
        let host = match parsed.port() {
            Some(p) => format!("{}:{p}", parsed.host_str().unwrap_or("")),
            None => parsed.host_str().unwrap_or("").into(),
        };
        let now = chrono::Utc::now();
        let date = now.format("%Y%m%d").to_string();
        let stamp = now.format("%Y%m%dT%H%M%SZ").to_string();
        let payload = hash(body);
        let signed = "host;x-amz-content-sha256;x-amz-date";
        let headers = format!("host:{host}\nx-amz-content-sha256:{payload}\nx-amz-date:{stamp}\n");
        let canonical = format!(
            "{}\n{}\n\n{}\n{}\n{}",
            method.as_str(),
            parsed.path(),
            headers,
            signed,
            payload
        );
        let scope = format!("{date}/garage/s3/aws4_request");
        let string = format!(
            "AWS4-HMAC-SHA256\n{stamp}\n{scope}\n{}",
            hash(canonical.as_bytes())
        );
        fn mac(key: &[u8], b: &[u8]) -> Vec<u8> {
            let mut h = Hmac::<Sha256>::new_from_slice(key).expect("HMAC key");
            h.update(b);
            h.finalize().into_bytes().to_vec()
        }
        let k = mac(format!("AWS4{}", self.secret).as_bytes(), date.as_bytes());
        let k = mac(&k, b"garage");
        let k = mac(&k, b"s3");
        let k = mac(&k, b"aws4_request");
        let authorization = format!(
            "AWS4-HMAC-SHA256 Credential={}/{}, SignedHeaders={}, Signature={}",
            self.access,
            scope,
            signed,
            hex::encode(mac(&k, string.as_bytes()))
        );
        self.client
            .request(method, url)
            .header("host", host)
            .header("x-amz-date", stamp)
            .header("x-amz-content-sha256", payload)
            .header("authorization", authorization)
            .header("content-type", "application/octet-stream")
            .body(body.to_vec())
            .send()
            .await
            .map_err(|_| ApiError::new(503, "object_storage_unavailable"))
    }
    pub async fn initialize(&self) -> Result<()> {
        let r = self.request(reqwest::Method::HEAD, None, &[]).await?;
        if r.status().is_success() {
            return Ok(());
        }
        let xml=b"<CreateBucketConfiguration xmlns=\"http://s3.amazonaws.com/doc/2006-03-01/\"><LocationConstraint>garage</LocationConstraint></CreateBucketConfiguration>";
        let r = self.request(reqwest::Method::PUT, None, xml).await?;
        if r.status().is_success() {
            Ok(())
        } else {
            Err(ApiError::new(503, "object_storage_unavailable"))
        }
    }
    pub async fn put(&self, id: &str, data: &[u8]) -> Result<()> {
        let r = self.request(reqwest::Method::PUT, Some(id), data).await?;
        if r.status().is_success() {
            Ok(())
        } else {
            Err(ApiError::new(503, "object_storage_unavailable"))
        }
    }
    pub async fn get(&self, id: &str) -> Result<Vec<u8>> {
        let r = self.request(reqwest::Method::GET, Some(id), &[]).await?;
        if !r.status().is_success() {
            return Err(ApiError::new(503, "object_storage_unavailable"));
        }
        Ok(r.bytes()
            .await
            .map_err(|_| ApiError::new(503, "object_storage_unavailable"))?
            .to_vec())
    }
    pub async fn delete(&self, id: &str) -> Result<()> {
        let r = self.request(reqwest::Method::DELETE, Some(id), &[]).await?;
        if r.status().is_success() {
            Ok(())
        } else {
            Err(ApiError::new(503, "object_storage_unavailable"))
        }
    }
    pub async fn delete_bucket(&self) -> Result<()> {
        let r = self.request(reqwest::Method::DELETE, None, &[]).await?;
        if r.status().is_success() {
            Ok(())
        } else {
            Err(ApiError::new(503, "object_storage_unavailable"))
        }
    }
    pub async fn matches(&self, id: &str, size: i64, digest: &str) -> Result<bool> {
        let b = self.get(id).await?;
        Ok(b.len() as i64 == size && hash(&b) == digest)
    }
}
