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

type RequestMetrics = extern "C" fn(u16, u16, u64);
static DIAGNOSTICS: std::sync::OnceLock<RequestMetrics> = std::sync::OnceLock::new();

pub fn set_diagnostic_request_callback(callback: RequestMetrics) {
    let _ = DIAGNOSTICS.set(callback);
}

#[derive(Clone)]
pub struct NativeTransport {
    base: String,
    http: reqwest::blocking::Client,
    /// Work offline: every request fails before touching the network.
    pub offline: bool,
}
impl NativeTransport {
    pub fn new(api_url: &str) -> Result<Self> {
        Self::with_timeout(api_url, std::time::Duration::from_secs(30))
    }

    pub fn with_timeout(api_url: &str, timeout: std::time::Duration) -> Result<Self> {
        // Redirects must not carry pairing credentials or bearer tokens to another host.
        Ok(Self {
            base: api_url.trim_end_matches('/').into(),
            // Hybrid post-quantum TLS (X25519MLKEM768) first, classical groups as fallback.
            http: reqwest::blocking::Client::builder()
                .use_preconfigured_tls(socialhub_crypto::tls::webpki_client_config(&[b"http/1.1"]))
                .timeout(timeout)
                .redirect(reqwest::redirect::Policy::none())
                .build()?,
            offline: false,
        })
    }
}
impl NativeTransport {
    fn send(&self, request: Request) -> Result<Response> {
        let Some(callback) = DIAGNOSTICS.get() else {
            return send(&self.http, &self.base, request);
        };
        const ROUTES: &[&str] = &[
            "account",
            "auth",
            "calls",
            "chat",
            "contacts",
            "devices",
            "diagnostic-reports",
            "directory",
            "events",
            "feed",
            "groups",
            "login",
            "media",
            "notifications",
            "pairing",
            "passkeys",
            "people",
            "posts",
            "profile",
            "public",
            "records",
            "reminders",
            "reports",
            "spaces",
            "sync",
        ];
        let segment = request
            .path
            .trim_start_matches('/')
            .split(['/', '?'])
            .next();
        let route = ROUTES
            .iter()
            .position(|code| Some(*code) == segment)
            .map_or(0, |i| i as u16 + 1);
        let start = std::time::Instant::now();
        let result = send(&self.http, &self.base, request);
        callback(
            route,
            result.as_ref().map_or(0, |response| response.status),
            start.elapsed().as_millis() as u64,
        );
        result
    }
}
impl Transport for NativeTransport {
    fn request(&mut self, request: Request) -> Result<Response> {
        ensure!(!self.offline, "offline");
        self.send(request)
    }
    fn request_many(&mut self, requests: Vec<Request>, parallel: usize) -> Vec<Result<Response>> {
        if self.offline {
            return requests
                .into_iter()
                .map(|_| Err(anyhow::anyhow!("offline")))
                .collect();
        }
        parallel_requests(requests, parallel, |r| self.send(r))
    }
}
/// Run `send` over `requests` on up to `parallel` scoped threads; results keep the input order.
pub fn parallel_requests<F>(
    requests: Vec<Request>,
    parallel: usize,
    send: F,
) -> Vec<Result<Response>>
where
    F: Fn(Request) -> Result<Response> + Sync,
{
    let n = requests.len();
    if n <= 1 || parallel <= 1 {
        return requests.into_iter().map(send).collect();
    }
    let queue = std::sync::Mutex::new(requests.into_iter().enumerate());
    let results = std::sync::Mutex::new((0..n).map(|_| None).collect::<Vec<_>>());
    std::thread::scope(|scope| {
        for _ in 0..parallel.min(n) {
            scope.spawn(|| loop {
                let next = queue.lock().map(|mut q| q.next()).unwrap_or(None);
                let Some((i, request)) = next else { break };
                let response = send(request);
                if let Ok(mut r) = results.lock() {
                    r[i] = Some(response);
                }
            });
        }
    });
    results
        .into_inner()
        .unwrap_or_default()
        .into_iter()
        .map(|r| r.unwrap_or_else(|| Err(anyhow::anyhow!("transport_failed"))))
        .collect()
}
/// Marks accounts this process creates as test accounts (`SOCIALHUB_TEST_ACCOUNT`, set by test
/// runs and scripts against a shared server): the server hides them from real people and erases
/// them a day later (docs/specs/test-accounts.md). The value is sent as is: the server's secret
/// (shared servers honour nothing else), or `1` for development and E2B servers.
pub const TEST_ACCOUNT_HEADER: &str = "x-socialhub-test-account";
fn test_account() -> Option<&'static str> {
    static VALUE: std::sync::OnceLock<Option<String>> = std::sync::OnceLock::new();
    VALUE
        .get_or_init(|| {
            std::env::var("SOCIALHUB_TEST_ACCOUNT")
                .ok()
                .filter(|v| (1..=256).contains(&v.len()) && v.bytes().all(|b| b.is_ascii_graphic()))
        })
        .as_deref()
}
fn send(http: &reqwest::blocking::Client, base: &str, request: Request) -> Result<Response> {
    ensure!(
        request.path.starts_with('/')
            && !request.path.starts_with("//")
            && !request.path.contains('#'),
        "invalid_request_path"
    );
    let mut r = http
        .request(request.method.parse()?, format!("{base}{}", request.path))
        .query(&request.query);
    for (key, value) in request.headers {
        r = r.header(key, value);
    }
    if let Some(value) = test_account() {
        r = r.header(TEST_ACCOUNT_HEADER, value);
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
impl Client<NativeTransport> {
    pub fn native(api_url: &str) -> Result<Self> {
        let mut client = Self::new(api_url, NativeTransport::new(api_url)?)?;
        client.device_platform = "cli".into();
        Ok(client)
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
    /// Sign-out on this device (AGENTS.md "Private data at rest"): the sealed journal and the
    /// media chunk cache (`<session>.media-cache`, ciphertext) are removed. The journal is
    /// overwritten with zeros first (best effort; it is ciphertext under the master key anyway).
    /// The lock file stays while the guard is held and holds no data.
    pub fn wipe(&self) -> Result<()> {
        let path = self.path().to_path_buf();
        if let Ok(meta) = fs::metadata(&path) {
            if let Ok(mut file) = OpenOptions::new().write(true).open(&path) {
                let zeros = vec![0u8; 64 * 1024];
                let mut left = meta.len();
                while left > 0 {
                    let n = left.min(zeros.len() as u64) as usize;
                    if file.write_all(&zeros[..n]).is_err() {
                        break;
                    }
                    left -= n as u64;
                }
                let _ = file.sync_all();
            }
            fs::remove_file(&path).with_context(|| format!("remove {}", path.display()))?;
        }
        let cache = path.with_extension("media-cache");
        if cache.exists() {
            fs::remove_dir_all(&cache).with_context(|| format!("remove {}", cache.display()))?;
        }
        Ok(())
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
        client.device_platform = "cli".into();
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
/// A file read chunk by chunk for media encryption.
pub struct FileSource {
    file: File,
    size: u64,
}
impl FileSource {
    pub fn open(path: &Path) -> Result<Self> {
        let file = File::open(path)?;
        let size = file.metadata()?.len();
        Ok(Self { file, size })
    }
}
impl crate::media::ChunkSource for FileSource {
    fn size(&self) -> u64 {
        self.size
    }
    fn read_chunk(&mut self, index: u64, buf: &mut Vec<u8>) -> Result<()> {
        use std::io::{Seek, SeekFrom};
        let chunk = socialhub_crypto::stream::CHUNK_SIZE as u64;
        let start = index * chunk;
        let len = self.size.saturating_sub(start).min(chunk) as usize;
        buf.clear();
        buf.resize(len, 0);
        self.file.seek(SeekFrom::Start(start))?;
        self.file.read_exact(buf)?;
        Ok(())
    }
}

/// On-disk cache of ciphertext media chunks (`<dir>/<object>-<index>`), private to the user and
/// bounded in size: the oldest files are evicted first. Cached bytes stay encrypted.
pub struct DiskCache {
    dir: PathBuf,
    limit: u64,
}
impl DiskCache {
    pub fn new(dir: impl Into<PathBuf>, limit: u64) -> Result<Self> {
        let dir = dir.into();
        let mut builder = fs::DirBuilder::new();
        builder.recursive(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::DirBuilderExt;
            builder.mode(0o700);
        }
        builder.create(&dir)?;
        Ok(Self { dir, limit })
    }
    fn path(&self, object_id: &str, index: u64) -> Option<PathBuf> {
        uuid::Uuid::parse_str(object_id)
            .ok()
            .map(|_| self.dir.join(format!("{object_id}-{index:06}")))
    }
    fn evict(&self) {
        let Ok(entries) = fs::read_dir(&self.dir) else {
            return;
        };
        let mut files: Vec<(std::time::SystemTime, u64, PathBuf)> = entries
            .flatten()
            .filter_map(|e| {
                let m = e.metadata().ok()?;
                Some((m.modified().ok()?, m.len(), e.path()))
            })
            .collect();
        let mut total: u64 = files.iter().map(|f| f.1).sum();
        files.sort();
        for (_, len, path) in files {
            if total <= self.limit {
                break;
            }
            if fs::remove_file(path).is_ok() {
                total -= len;
            }
        }
    }
}
impl crate::media::ChunkCache for DiskCache {
    fn get(&mut self, object_id: &str, index: u64) -> Option<Vec<u8>> {
        fs::read(self.path(object_id, index)?).ok()
    }
    fn put(&mut self, object_id: &str, index: u64, ciphertext: &[u8]) {
        let Some(path) = self.path(object_id, index) else {
            return;
        };
        let Ok(mut temp) = tempfile::Builder::new()
            .prefix(".chunk-")
            .tempfile_in(&self.dir)
        else {
            return;
        };
        if temp.write_all(ciphertext).is_ok() && temp.persist(path).is_ok() {
            self.evict();
        }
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
