//! Native adapters. Never linked into the portable core unless explicitly requested.
use crate::{Client, Journal, Request, Response, Transport};
use anyhow::{ensure, Context, Result};
use fs2::FileExt;
use serde_json::Value;
use std::{
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    path::{Path, PathBuf},
    sync::Arc,
};

pub struct NativeTransport {
    base: String,
    http: reqwest::blocking::Client,
    /// Work offline: every request fails before touching the network.
    pub offline: bool,
}
impl NativeTransport {
    pub fn new(api_url: &str) -> Result<Self> {
        // Redirects must not carry pairing credentials or bearer tokens to another host.
        Ok(Self {
            base: api_url.trim_end_matches('/').into(),
            http: reqwest::blocking::Client::builder()
                .timeout(std::time::Duration::from_secs(30))
                .redirect(reqwest::redirect::Policy::none())
                .build()?,
            offline: false,
        })
    }
}
impl Transport for NativeTransport {
    fn request(&mut self, request: Request) -> Result<Response> {
        ensure!(!self.offline, "offline");
        ensure!(
            request.path.starts_with('/')
                && !request.path.starts_with("//")
                && !request.path.contains('#'),
            "invalid_request_path"
        );
        let mut r = self
            .http
            .request(
                request.method.parse()?,
                format!("{}{}", self.base, request.path),
            )
            .query(&request.query);
        for (key, value) in request.headers {
            r = r.header(key, value);
        }
        if let Some(json) = request.json {
            r = r.json(&json);
        }
        if let Some(body) = request.body {
            r = r.body(body);
        }
        let response = r.send().map_err(|_| anyhow::anyhow!("transport_failed"))?;
        let status = response.status().as_u16();
        let is_json = response
            .headers()
            .get("content-type")
            .and_then(|h| h.to_str().ok())
            .is_some_and(|t| t.starts_with("application/json"));
        // Match prototype attachment bounds and bound untrusted allocations.
        ensure!(
            response.content_length().unwrap_or(0) <= 16 * 1024 * 1024,
            "response_too_large"
        );
        let mut body = vec![];
        std::io::Read::take(response, 16 * 1024 * 1024 + 1).read_to_end(&mut body)?;
        ensure!(body.len() <= 16 * 1024 * 1024, "response_too_large");
        let json = if is_json {
            Some(serde_json::from_slice(&body)?)
        } else {
            None
        };
        Ok(Response { status, json, body })
    }
}
impl Client<NativeTransport> {
    pub fn native(api_url: &str) -> Result<Self> {
        Self::new(api_url, NativeTransport::new(api_url)?)
    }
}

#[derive(Clone)]
pub struct SessionStore {
    pub path: PathBuf,
}
impl SessionStore {
    pub fn new(path: impl Into<PathBuf>) -> Self {
        Self { path: path.into() }
    }
    pub fn exists(&self) -> bool {
        self.path.exists()
    }
    pub fn locked(&self) -> Result<SessionGuard> {
        let parent = self
            .path
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or_else(|| Path::new("."));
        if !parent.exists() {
            let mut builder = fs::DirBuilder::new();
            builder.recursive(true);
            #[cfg(unix)]
            {
                use std::os::unix::fs::DirBuilderExt;
                builder.mode(0o700);
            }
            builder.create(parent)?;
        }
        let mut options = OpenOptions::new();
        options.create(true).truncate(false).read(true).write(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let file = options.open(self.path.with_extension("lock"))?;
        file.lock_exclusive()?;
        Ok(SessionGuard {
            inner: Arc::new(LockedStore {
                path: self.path.clone(),
                _lock: file,
            }),
        })
    }
}
struct LockedStore {
    path: PathBuf,
    _lock: File,
}
#[derive(Clone)]
pub struct SessionGuard {
    inner: Arc<LockedStore>,
}
impl SessionGuard {
    pub fn path(&self) -> &Path {
        &self.inner.path
    }
    pub fn exists(&self) -> bool {
        self.path().exists()
    }
    pub fn attach<T: Transport>(&self, client: &mut Client<T>) {
        client.journal = Some(Box::new(self.clone()));
    }
    pub fn save<T: Transport>(&self, client: &Client<T>) -> Result<()> {
        self.save_record(&client.encrypted_record()?)
    }
    fn save_record(&self, record: &Value) -> Result<()> {
        let parent = self
            .path()
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or_else(|| Path::new("."));
        let mut temp = tempfile::Builder::new()
            .prefix(".journal-")
            .tempfile_in(parent)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            temp.as_file()
                .set_permissions(fs::Permissions::from_mode(0o600))?;
        }
        serde_json::to_writer(&mut temp, record)?;
        temp.flush()?;
        temp.as_file().sync_all()?;
        temp.persist(self.path()).map_err(|e| e.error)?;
        File::open(parent)?.sync_all()?;
        Ok(())
    }
    pub fn load_with_transport<T: Transport>(
        &self,
        password: &str,
        transport: T,
    ) -> Result<Client<T>> {
        let metadata = fs::metadata(self.path())?;
        ensure!(metadata.len() <= 64 * 1024 * 1024, "journal_too_large");
        let record: Value = serde_json::from_slice(&fs::read(self.path())?)?;
        let mut client = Client::from_record(&record, password, transport)?;
        self.attach(&mut client);
        Ok(client)
    }
    pub fn load(&self, password: &str) -> Result<Client<NativeTransport>> {
        let record: Value = serde_json::from_slice(&fs::read(self.path())?)?;
        let url = record["api_url"].as_str().context("invalid_journal")?;
        self.load_with_transport(password, NativeTransport::new(url)?)
    }
}
impl Journal for SessionGuard {
    fn save(&mut self, record: &Value) -> Result<()> {
        self.save_record(record)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    struct NoNetwork;
    impl Transport for NoNetwork {
        fn request(&mut self, _: Request) -> Result<Response> {
            anyhow::bail!("unexpected_network")
        }
    }
    #[test]
    fn journal_replace_is_private_and_writer_lease_follows_client() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("device.json");
        let store = SessionStore::new(&path);
        let guard = store.locked().unwrap();
        let mut c = Client::new("http://localhost:8017", NoNetwork).unwrap();
        c.create_bundle("private journal password", None).unwrap();
        c.account = serde_json::json!({"id":c.bundle["account_id"]});
        c.revision = serde_json::json!(1);
        c.email = serde_json::json!("a@example.test");
        guard.attach(&mut c);
        c.persist().unwrap();
        let restored = guard
            .load_with_transport("private journal password", NoNetwork)
            .unwrap();
        assert_eq!(c.device_id, restored.device_id);
        assert_eq!(c.master, restored.master);
        let lock = OpenOptions::new()
            .read(true)
            .write(true)
            .open(path.with_extension("lock"))
            .unwrap();
        drop(guard);
        assert!(FileExt::try_lock_exclusive(&lock).is_err());
        drop(c);
        assert!(FileExt::try_lock_exclusive(&lock).is_err());
        drop(restored);
        FileExt::try_lock_exclusive(&lock).unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(
                fs::metadata(path).unwrap().permissions().mode() & 0o777,
                0o600
            );
        }
    }
}
