//! S3 Signature V4 adapter (path-style by default, virtual-host style optional). Objects are already
//! ciphertext on arrival. The signing region is `SOCIALHUB_S3_REGION` (`garage` for Garage; the
//! location code such as `fsn1` for Hetzner Object Storage, docs/runbooks/hetzner-migration.md).
//! The server never hands out presigned URLs: clients only talk to the API, so a browser needs no
//! bucket CORS rule.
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
    region: String,
    virtual_host: bool,
}
impl ObjectStore {
    pub fn new(s: &Settings) -> anyhow::Result<Self> {
        Ok(Self {
            client: crate::http::builder()
                .timeout(std::time::Duration::from_secs(30))
                .build()?,
            endpoint: s.s3_endpoint.trim_end_matches('/').into(),
            bucket: s.s3_bucket.clone(),
            access: s.s3_access_key.clone(),
            secret: s.s3_secret_key.clone(),
            region: s.s3_region.clone(),
            virtual_host: s.s3_addressing.eq_ignore_ascii_case("virtual"),
        })
    }
    /// Request URL and `Host` header for a key (or the bucket itself when `key` is `None`).
    fn target(&self, key: Option<&str>) -> Result<(String, String)> {
        let base = url::Url::parse(&self.endpoint)
            .map_err(|_| ApiError::new(503, "object_storage_unavailable"))?;
        let mut host = base.host_str().unwrap_or("").to_string();
        if self.virtual_host {
            host = format!("{}.{host}", self.bucket);
        }
        let authority = match base.port() {
            Some(p) => format!("{host}:{p}"),
            None => host,
        };
        let key = key.map(|k| format!("/{k}")).unwrap_or_default();
        let path = if self.virtual_host {
            if key.is_empty() {
                "/".to_string()
            } else {
                key
            }
        } else {
            format!("/{}{key}", self.bucket)
        };
        Ok((format!("{}://{authority}{path}", base.scheme()), authority))
    }
    async fn request(
        &self,
        method: reqwest::Method,
        key: Option<&str>,
        body: &[u8],
    ) -> Result<reqwest::Response> {
        let (url, host) = self.target(key)?;
        let parsed =
            url::Url::parse(&url).map_err(|_| ApiError::new(503, "object_storage_unavailable"))?;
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
        let scope = format!("{date}/{}/s3/aws4_request", self.region);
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
        let k = mac(&k, self.region.as_bytes());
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
        let xml=format!("<CreateBucketConfiguration xmlns=\"http://s3.amazonaws.com/doc/2006-03-01/\"><LocationConstraint>{}</LocationConstraint></CreateBucketConfiguration>", self.region);
        let r = self
            .request(reqwest::Method::PUT, None, xml.as_bytes())
            .await?;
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
#[cfg(test)]
mod tests {
    use super::*;
    fn store(endpoint: &str, addressing: &str) -> ObjectStore {
        let s = Settings {
            s3_endpoint: endpoint.into(),
            s3_bucket: "socialhub-encrypted".into(),
            s3_region: "fsn1".into(),
            s3_addressing: addressing.into(),
            ..Settings::default()
        };
        ObjectStore::new(&s).unwrap()
    }
    #[test]
    fn path_style_puts_the_bucket_in_the_path() {
        let o = store("https://fsn1.your-objectstorage.com/", "path");
        assert_eq!(
            o.target(Some("a/b")).unwrap(),
            (
                "https://fsn1.your-objectstorage.com/socialhub-encrypted/a/b".into(),
                "fsn1.your-objectstorage.com".into()
            )
        );
        assert_eq!(
            o.target(None).unwrap().0,
            "https://fsn1.your-objectstorage.com/socialhub-encrypted"
        );
    }
    #[test]
    fn virtual_style_puts_the_bucket_in_the_host_and_keeps_the_port() {
        let o = store("http://s3.garage.localhost:9017", "virtual");
        assert_eq!(
            o.target(Some("k")).unwrap(),
            (
                "http://socialhub-encrypted.s3.garage.localhost:9017/k".into(),
                "socialhub-encrypted.s3.garage.localhost:9017".into()
            )
        );
        assert_eq!(
            o.target(None).unwrap().0,
            "http://socialhub-encrypted.s3.garage.localhost:9017/"
        );
    }
}
