//! The shared client core for the native Apple apps, as a small C ABI.
//!
//! It wraps the same JSON operation dispatcher the web app runs in its worker
//! (`socialhub_web_core::Session`), with the native HTTPS transport. The boundary matches the
//! web build: `call(op, args) -> result`, so the Swift and TypeScript clients send the same ops.
//!
//! Durability follows the web worker: after a call the app takes the encrypted journal record
//! (`sh_core_take_journal`) and commits it to a file before showing the result, and keeps the
//! master key (`sh_core_master`) in the Keychain. `sh_core_restore` reopens the device.
//!
//! Every string result is a JSON envelope: `{"ok":true,"result":…}` or
//! `{"ok":false,"error":"<status>: <code>"}`. A handle must be used from one thread at a time
//! (the Swift side serializes calls on one actor). Returned strings and byte buffers are freed
//! with `sh_string_free` / `sh_bytes_free`.
use anyhow::{Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Value};
#[cfg(not(target_os = "watchos"))]
use socialhub_client_core::native::NativeTransport as PlatformTransport;
#[cfg(target_os = "watchos")]
mod watch_transport;
use socialhub_web_core::Session;
use std::{
    ffi::{c_char, CStr, CString},
    panic::{catch_unwind, AssertUnwindSafe},
    ptr,
};
#[cfg(target_os = "watchos")]
use watch_transport::WatchTransport as PlatformTransport;

// The Signal/Telegram import bridge (module SocialHubSignalImport) ships in this same library;
// its `#[no_mangle]` C functions are part of the static archive through this dependency.
#[cfg(not(target_os = "watchos"))]
pub use socialhub_signal_import_bridge as signal_import;

/// Guests from the native apps register as non-attested devices until App Attest is verified.
pub const PLATFORM: &str = "non_attested";

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// Safe Rust face of the bridge (used by the C functions and by Rust tests).
pub struct AppleCore(Session<PlatformTransport>);

impl AppleCore {
    #[cfg(not(target_os = "watchos"))]
    pub fn new(api_url: &str) -> Result<Self> {
        Self::with_transport(api_url, PlatformTransport::new(api_url)?)
    }
    fn with_transport(api_url: &str, transport: PlatformTransport) -> Result<Self> {
        Ok(Self(
            Session::new(api_url, transport, now_ms)?.with_platform(PLATFORM),
        ))
    }
    pub fn restore(&mut self, record: &Value, master_b64: &str) -> Result<Value> {
        self.0.restore(record, &Value::String(master_b64.into()))
    }
    pub fn call(&mut self, op: &str, args: &Value, bytes: Option<&[u8]>) -> Result<Value> {
        #[cfg(not(target_os = "watchos"))]
        match op {
            "share_upload_identity" => return self.0.share_upload_identity(args),
            "share_send_staged" => return self.0.send_staged_share(args),
            _ => {}
        }
        self.0.call(op, args, bytes)
    }
    pub fn take_journal(&self) -> Option<Value> {
        self.0.take_journal()
    }
    pub fn master(&self) -> Option<String> {
        self.0.master().as_str().map(str::to_owned)
    }
    pub fn contact_photo(&mut self, id: &str) -> Result<Vec<u8>> {
        self.0.contact_photo(id)
    }
    pub fn post_media(&mut self, post: &str, index: usize, part: &str) -> Result<Vec<u8>> {
        self.0.post_media(post, index, part)
    }
    pub fn profile_image(&mut self, person: &str, kind: &str, size: &str) -> Result<Vec<u8>> {
        self.0.profile_image(person, kind, size)
    }
    /// A profile background's bytes (`size` "card" ≈640 px or "header" ≈1600 px).
    pub fn profile_background(&mut self, person: &str, kind: &str, size: &str) -> Result<Vec<u8>> {
        self.0.profile_background(person, kind, size)
    }
    pub fn chat_file(&mut self, chat: &str, message: &str) -> Result<Vec<u8>> {
        self.0.chat_file(chat, message)
    }
    pub fn chat_backup_file(&mut self) -> Result<Vec<u8>> {
        self.0.chat_backup_file()
    }
    pub fn chat_media(
        &mut self,
        chat: &str,
        message: &str,
        index: usize,
        part: &str,
    ) -> Result<Vec<u8>> {
        self.0.chat_media(chat, message, index, part)
    }
    pub fn group_photo(&mut self, chat: &str, size: &str) -> Result<Vec<u8>> {
        self.0.group_photo(chat, size)
    }
    pub fn sticker_bytes(&mut self, id: &str, part: &str) -> Result<Vec<u8>> {
        self.0.sticker_bytes(id, part)
    }
    pub fn draft_media(&mut self, handle: &str, part: &str) -> Result<Vec<u8>> {
        self.0.draft_media(handle, part)
    }
    pub fn chat_sticker(&mut self, chat: &str, message: &str, part: &str) -> Result<Vec<u8>> {
        self.0.chat_sticker(chat, message, part)
    }
    pub fn telegram_sticker_file(&mut self, file_id: &str, ticket: &str) -> Result<Vec<u8>> {
        self.0.telegram_sticker_file(file_id, ticket)
    }
}

/// Opaque handle for C.
pub struct SHCore(AppleCore);

fn envelope(result: Result<Value>) -> Value {
    match result {
        Ok(value) => json!({"ok": true, "result": value}),
        // `{:#}` keeps the context chain, as the web worker reports it.
        Err(error) => json!({"ok": false, "error": format!("{error:#}")}),
    }
}
fn to_c(value: Value) -> *mut c_char {
    // JSON never contains an interior NUL (it is escaped), so this cannot fail.
    CString::new(value.to_string()).map_or(ptr::null_mut(), CString::into_raw)
}
unsafe fn text<'a>(pointer: *const c_char, name: &str) -> Result<&'a str> {
    anyhow::ensure!(!pointer.is_null(), "missing_{name}");
    CStr::from_ptr(pointer)
        .to_str()
        .with_context(|| format!("invalid_{name}"))
}
/// Runs `body`, turning errors and panics into an error envelope.
fn guarded(body: impl FnOnce() -> Result<Value>) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(body))
        .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    to_c(envelope(result))
}

#[cfg(not(target_os = "watchos"))]
fn provenance_code(source: Option<&str>) -> u8 {
    match source {
        Some("c2pa") => 1,
        Some("iptc") => 2,
        _ => 0,
    }
}

/// Read the original image, independently of any authenticated core session.
///
/// # Safety
/// `bytes` must point to `len` readable bytes for the duration of the call.
#[cfg(not(target_os = "watchos"))]
#[no_mangle]
pub unsafe extern "C" fn sh_core_image_provenance(bytes: *const u8, len: usize) -> u8 {
    catch_unwind(|| {
        if bytes.is_null() || len == 0 || len > isize::MAX as usize {
            return 0;
        }
        let bytes = unsafe { std::slice::from_raw_parts(bytes, len) };
        provenance_code(socialhub_web_core::declared_ai(
            std::io::Cursor::new(bytes),
            "",
        ))
    })
    .unwrap_or(0)
}

/// Read the original video via a seekable file handle, without loading the complete video.
///
/// # Safety
/// `path` must point to a valid NUL-terminated UTF-8 string.
#[cfg(not(target_os = "watchos"))]
#[no_mangle]
pub unsafe extern "C" fn sh_core_video_provenance(path: *const c_char) -> u8 {
    catch_unwind(|| {
        let path = std::path::Path::new(unsafe { text(path, "path") }.ok()?);
        let file = std::fs::File::open(path).ok()?;
        let format = path
            .extension()
            .and_then(|ext| ext.to_str())
            .unwrap_or_default();
        Some(provenance_code(socialhub_web_core::declared_ai(
            file, format,
        )))
    })
    .ok()
    .flatten()
    .unwrap_or(0)
}

/// Fetch link metadata on this device, independently of any authenticated core session.
///
/// # Safety
/// `address` must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
#[cfg(not(target_os = "watchos"))]
pub unsafe extern "C" fn sh_core_link_preview(address: *const c_char) -> *mut c_char {
    guarded(|| {
        let address = text(address, "address")?;
        let preview = socialhub_client_core::link_preview::native::fetch_link_preview(address)?;
        Ok(serde_json::to_value(preview)?)
    })
}

/// A new core for `api_url` (for example `https://example.org/api`); NULL if the URL is invalid.
///
/// # Safety
/// `api_url` must be a valid NUL-terminated string.
#[no_mangle]
#[cfg(not(target_os = "watchos"))]
pub unsafe extern "C" fn sh_core_new(api_url: *const c_char) -> *mut SHCore {
    catch_unwind(|| {
        let url = text(api_url, "api_url").ok()?;
        AppleCore::new(url)
            .ok()
            .map(|core| Box::into_raw(Box::new(SHCore(core))))
    })
    .ok()
    .flatten()
    .unwrap_or(ptr::null_mut())
}

/// Register a file and stage file-backed, encrypted requests for an Apple background session.
///
/// # Safety
/// `args` must be a NUL-terminated JSON string. The source and destination must be
/// owned by the extension in its shared application group.
#[cfg(all(unix, not(target_os = "watchos")))]
#[no_mangle]
pub unsafe extern "C" fn sh_share_stage_file(args: *const c_char) -> *mut c_char {
    guarded(|| {
        use socialhub_client_core::{Client, Request, Response, Transport};
        use std::{collections::BTreeMap, path::Path};

        struct ShareTransport {
            native: PlatformTransport,
            headers: BTreeMap<String, String>,
        }
        impl Transport for ShareTransport {
            fn request(&mut self, mut request: Request) -> Result<Response> {
                anyhow::ensure!(
                    request.method == "POST" && request.path == "/media",
                    "invalid_share_request"
                );
                request.headers.extend(self.headers.clone());
                self.native.request(request)
            }
        }

        let args: Value = serde_json::from_str(text(args, "share_args")?)?;
        let api = socialhub_client_core::text(&args["identity"]["api_url"])?;
        anyhow::ensure!(api.starts_with("https://"), "invalid_share_origin");
        let headers = serde_json::from_value(args["identity"]["headers"].clone())?;
        let transport = ShareTransport {
            native: PlatformTransport::with_timeout(api, std::time::Duration::from_secs(4))?,
            headers,
        };
        let mut client = Client::new(api, transport)?;
        client.device_id = socialhub_client_core::text(&args["identity"]["device_id"])?.to_owned();
        let source = Path::new(socialhub_client_core::text(&args["source"])?);
        let directory = Path::new(socialhub_client_core::text(&args["directory"])?);
        let stage = socialhub_client_core::media::ShareFileStage {
            chat: socialhub_client_core::text(&args["chat"])?,
            filename: socialhub_client_core::text(&args["filename"])?,
            mime: socialhub_client_core::text(&args["mime"])?,
            directory,
            expiry: args["identity"]["expiry"][socialhub_client_core::text(&args["chat"])?]
                .as_u64(),
        };
        let input = std::fs::File::open(source)?;
        let limit = socialhub_client_core::media_meta::files::MAX_DOCUMENT_BYTES;
        if input.metadata()?.len() > limit {
            let mut reader = socialhub_client_core::native::FileSource::open(source)?;
            return client.stage_large_share_file(&stage, &mut reader);
        }
        use std::io::Read as _;
        let mut bytes = Vec::new();
        input.take(limit + 1).read_to_end(&mut bytes)?;
        let result = client.stage_share_file(&stage, &bytes);
        bytes.fill(0);
        result
    })
}

/// Create a watchOS core using the application's URLSession callback.
///
/// # Safety
/// The URL must be a NUL-terminated UTF-8 string. The callback must stay valid for the
/// lifetime of the core and may use the borrowed pointers only until it returns.
#[cfg(target_os = "watchos")]
#[no_mangle]
pub unsafe extern "C" fn sh_core_new_watch(
    url: *const c_char,
    request: Option<watch_transport::Network>,
) -> *mut SHCore {
    catch_unwind(|| {
        let api_url = text(url, "api_url").ok()?;
        let transport = PlatformTransport {
            base: api_url.trim_end_matches('/').to_owned(),
            request: request?,
        };
        AppleCore::with_transport(api_url, transport)
            .ok()
            .map(|core| Box::into_raw(Box::new(SHCore(core))))
    })
    .ok()
    .flatten()
    .unwrap_or(ptr::null_mut())
}

/// # Safety
/// `core` must come from `sh_core_new` and not be used afterwards.
#[no_mangle]
pub unsafe extern "C" fn sh_core_free(core: *mut SHCore) {
    if !core.is_null() {
        drop(Box::from_raw(core));
    }
}

/// Reopen the device from its journal record (JSON) and master key (base64). Envelope result.
///
/// # Safety
/// `core` must be a live handle; the strings must be valid NUL-terminated UTF-8.
#[no_mangle]
pub unsafe extern "C" fn sh_core_restore(
    core: *mut SHCore,
    record: *const c_char,
    master: *const c_char,
) -> *mut c_char {
    guarded(|| {
        let core = core.as_mut().context("missing_core")?;
        let record: Value = serde_json::from_str(text(record, "record")?)
            .map_err(|_| anyhow::anyhow!("invalid_json"))?;
        core.0.restore(&record, text(master, "master")?)
    })
}

/// One core operation. `args` is a JSON object; `bytes` (may be NULL) carries a photo or file.
/// Envelope result.
///
/// QR codes from the `qr_material` op (docs/specs/offline-qr.md), with no core handle: the app
/// calls this on any thread while the core's serial queue may be blocked on the network.
/// Envelope result like `qr_code_local`.
///
/// # Safety
/// `material` must be valid NUL-terminated UTF-8 JSON.
#[no_mangle]
pub unsafe extern "C" fn sh_qr_codes(
    material: *const c_char,
    now_ms: f64,
    count: usize,
) -> *mut c_char {
    guarded(|| {
        let material: Value = serde_json::from_str(text(material, "material")?)
            .map_err(|_| anyhow::anyhow!("invalid_json"))?;
        socialhub_client_core::qr_codes::codes_from_material(&material, now_ms as i64, count)
    })
}

/// # Safety
/// `core` must be a live handle; `op`/`args` valid NUL-terminated UTF-8; `bytes` must point to
/// `len` readable bytes when not NULL.
#[no_mangle]
pub unsafe extern "C" fn sh_core_call(
    core: *mut SHCore,
    op: *const c_char,
    args: *const c_char,
    bytes: *const u8,
    len: usize,
) -> *mut c_char {
    guarded(|| {
        let core = core.as_mut().context("missing_core")?;
        let op = text(op, "op")?;
        let args: Value = if args.is_null() {
            json!({})
        } else {
            serde_json::from_str(text(args, "args")?)
                .map_err(|_| anyhow::anyhow!("invalid_json"))?
        };
        let bytes = (!bytes.is_null()).then(|| std::slice::from_raw_parts(bytes, len));
        core.0.call(op, &args, bytes)
    })
}

/// The encrypted journal record to commit, or NULL when nothing changed since the last take.
///
/// # Safety
/// `core` must be a live handle.
#[no_mangle]
pub unsafe extern "C" fn sh_core_take_journal(core: *mut SHCore) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        core.as_ref().and_then(|core| core.0.take_journal())
    }))
    .ok()
    .flatten()
    .map_or(ptr::null_mut(), to_c)
}

/// The base64 master key (for the Keychain), or NULL before an identity exists.
///
/// # Safety
/// `core` must be a live handle.
#[no_mangle]
pub unsafe extern "C" fn sh_core_master(core: *mut SHCore) -> *mut c_char {
    catch_unwind(AssertUnwindSafe(|| {
        core.as_ref().and_then(|core| core.0.master())
    }))
    .ok()
    .flatten()
    .and_then(|master| CString::new(master).ok())
    .map_or(ptr::null_mut(), CString::into_raw)
}

unsafe fn bytes_out(result: Result<Vec<u8>>, len: *mut usize, error: *mut *mut c_char) -> *mut u8 {
    match result {
        Ok(bytes) => {
            let boxed = bytes.into_boxed_slice();
            if !len.is_null() {
                *len = boxed.len();
            }
            Box::into_raw(boxed) as *mut u8
        }
        Err(e) => {
            if !error.is_null() {
                *error = CString::new(format!("{e:#}")).map_or(ptr::null_mut(), CString::into_raw);
            }
            ptr::null_mut()
        }
    }
}

/// Decrypted bytes of a contact photo; NULL with `*error` set (free it) on failure.
///
/// # Safety
/// `core` must be a live handle, `id` valid UTF-8, `len`/`error` writable or NULL.
#[no_mangle]
pub unsafe extern "C" fn sh_core_contact_photo(
    core: *mut SHCore,
    id: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut()
            .context("missing_core")?
            .0
            .contact_photo(text(id, "id")?)
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// Decrypted bytes of a chat attachment; NULL with `*error` set (free it) on failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_chat_file(
    core: *mut SHCore,
    chat: *const c_char,
    message: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut()
            .context("missing_core")?
            .0
            .chat_file(text(chat, "chat")?, text(message, "message")?)
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// An encrypted backup file of this device's chat history (docs/specs/chat-history.md); NULL
/// with `*error` set (free it) on failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_chat_backup_file(
    core: *mut SHCore,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut().context("missing_core")?.0.chat_backup_file()
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// A group chat's photo (`size`: "thumb" or "large"), decrypted and checked against its image
/// check (docs/specs/group-chats.md); NULL with `*error` set (free it) on failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_group_photo(
    core: *mut SHCore,
    chat: *const c_char,
    size: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut()
            .context("missing_core")?
            .0
            .group_photo(text(chat, "chat")?, text(size, "size")?)
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// One size of a chat photo or video (`part`: "thumb", "feed", "poster" or "full"), decrypted
/// (docs/specs/chat-media.md); NULL with `*error` set (free it) on failure (`410` when expired).
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_chat_media(
    core: *mut SHCore,
    chat: *const c_char,
    message: *const c_char,
    index: usize,
    part: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut().context("missing_core")?.0.chat_media(
            text(chat, "chat")?,
            text(message, "message")?,
            index,
            text(part, "part")?,
        )
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// Decrypted bytes of a post's media item (`part`: "full" or "preview"), for a post opened
/// by a feed or profile page op; NULL with `*error` set (free it) on failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_post_media(
    core: *mut SHCore,
    post: *const c_char,
    index: usize,
    part: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut().context("missing_core")?.0.post_media(
            text(post, "post")?,
            index,
            text(part, "part")?,
        )
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// A profile image's bytes (`person` "me" or an account id, `kind` "public"/"private",
/// `size` "small"/"medium"/"large", "thumb" = small; a picture saved before the three sizes
/// serves medium and large from its large variant); NULL with `*error` set (free it) on failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_profile_image(
    core: *mut SHCore,
    person: *const c_char,
    kind: *const c_char,
    size: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut().context("missing_core")?.0.profile_image(
            text(person, "person")?,
            text(kind, "kind")?,
            text(size, "size")?,
        )
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// A profile background's bytes (`person` "me" or an account id, `kind` "public"/"private",
/// `size` "card"/"header"; docs/specs/profile-images.md "Backgrounds"); NULL with `*error` set
/// (free it) on failure. A connection's private one is decrypted and verified here.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_profile_background(
    core: *mut SHCore,
    person: *const c_char,
    kind: *const c_char,
    size: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut().context("missing_core")?.0.profile_background(
            text(person, "person")?,
            text(kind, "kind")?,
            text(size, "size")?,
        )
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// Decrypted artwork of a library sticker (`part`: "main", "still" or "anim",
/// docs/specs/stickers.md); NULL with `*error` set (free it) on failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_sticker_bytes(
    core: *mut SHCore,
    id: *const c_char,
    part: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut()
            .context("missing_core")?
            .0
            .sticker_bytes(text(id, "id")?, text(part, "part")?)
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// One part of an opened synced draft's media item (`part`: "file", "preview", "feed", "poster"
/// or "document"), decrypted here (docs/specs/posting.md "Drafts"); NULL with `*error` set (free
/// it) on failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_draft_media(
    core: *mut SHCore,
    handle: *const c_char,
    part: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut()
            .context("missing_core")?
            .0
            .draft_media(text(handle, "handle")?, text(part, "part")?)
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// A part of a received own-pack sticker (`part`: "media", "still" or "anim"), decrypted from
/// the chat's message (docs/specs/stickers.md "Sending"); NULL with `*error` set (free it) on
/// failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_chat_sticker(
    core: *mut SHCore,
    chat: *const c_char,
    message: *const c_char,
    part: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut().context("missing_core")?.0.chat_sticker(
            text(chat, "chat")?,
            text(message, "message")?,
            text(part, "part")?,
        )
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// One file of a looked-up Telegram sticker pack (`file_id` and `ticket` from the
/// `telegram_sticker_set` op), fetched through the server's Bot API helper; NULL with `*error`
/// set (free it) on failure.
///
/// # Safety
/// As `sh_core_contact_photo`.
#[no_mangle]
pub unsafe extern "C" fn sh_core_telegram_sticker_file(
    core: *mut SHCore,
    file_id: *const c_char,
    ticket: *const c_char,
    len: *mut usize,
    error: *mut *mut c_char,
) -> *mut u8 {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Vec<u8>> {
        core.as_mut()
            .context("missing_core")?
            .0
            .telegram_sticker_file(text(file_id, "file_id")?, text(ticket, "ticket")?)
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("core_panicked")));
    bytes_out(result, len, error)
}

/// # Safety
/// `value` must come from this library (or be NULL).
#[no_mangle]
pub unsafe extern "C" fn sh_string_free(value: *mut c_char) {
    if !value.is_null() {
        drop(CString::from_raw(value));
    }
}

/// # Safety
/// `bytes`/`len` must come from `sh_core_contact_photo`, `sh_core_chat_file`, `sh_core_chat_media`,
/// `sh_core_group_photo` or `sh_core_post_media` (or be NULL).
#[no_mangle]
pub unsafe extern "C" fn sh_bytes_free(bytes: *mut u8, len: usize) {
    if !bytes.is_null() {
        drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(
            bytes, len,
        )));
    }
}

/// Home's picks (docs/specs/home.md): `op` is "plan", "visitor", "catch_up" or "hide", `input` its
/// JSON. Returns the usual envelope; free with `sh_string_free`. Pure: no core handle, no network,
/// nothing kept.
///
/// # Safety
/// `op` and `input` must be NUL-terminated strings.
#[no_mangle]
pub unsafe extern "C" fn sh_home(op: *const c_char, input: *const c_char) -> *mut c_char {
    guarded(|| {
        let result = socialhub_home::call(text(op, "op")?, text(input, "input")?)?;
        Ok(serde_json::from_str(&result)?)
    })
}

/// Voice pauses (docs/specs/chat-files.md "Pauses"): the detector, loaded once from the model
/// compiled into this library.
#[cfg(not(target_os = "watchos"))]
static VOICE_PAUSES: std::sync::OnceLock<std::result::Result<socialhub_vad::Detector, String>> =
    std::sync::OnceLock::new();

/// Where nobody speaks in a voice message: `samples` are 16 kHz mono floats. Returns the envelope
/// `{"ok":true,"result":{"duration","shortened","speech":[[s,e]…],"cuts":[[s,e]…]}}` (seconds) or
/// `{"ok":false,"error":"voice_pauses_unavailable"|…}`; free with `sh_string_free`. Only times
/// leave this call.
///
/// # Safety
/// `samples` must point to `len` floats.
#[no_mangle]
#[cfg(not(target_os = "watchos"))]
pub unsafe extern "C" fn sh_voice_pause_cuts(samples: *const f32, len: usize) -> *mut c_char {
    guarded(|| {
        anyhow::ensure!(!samples.is_null() && len > 0, "invalid_samples");
        let detector = VOICE_PAUSES
            .get_or_init(|| {
                let model = socialhub_vad::embedded_model().ok_or("voice_pauses_unavailable")?;
                socialhub_vad::Detector::new(model).map_err(|e| e.to_string())
            })
            .as_ref()
            .map_err(|e| anyhow::anyhow!("{e}"))?;
        socialhub_vad::analyse(detector, std::slice::from_raw_parts(samples, len))
    })
}

/// Loaded face matchers by model path (loading takes about half a second; keep it for retries).
#[cfg(not(target_os = "watchos"))]
static FACE_MATCHERS: std::sync::Mutex<Vec<(String, std::sync::Arc<socialhub_face::Matcher>)>> =
    std::sync::Mutex::new(Vec::new());

#[cfg(not(target_os = "watchos"))]
fn face_matcher(path: &str) -> Result<std::sync::Arc<socialhub_face::Matcher>> {
    let mut cache = FACE_MATCHERS
        .lock()
        .map_err(|_| anyhow::anyhow!("face_model_unavailable"))?;
    if let Some((_, m)) = cache.iter().find(|(p, _)| p == path) {
        return Ok(m.clone());
    }
    let bytes = std::fs::read(path).context("face_model_unavailable")?;
    let m = std::sync::Arc::new(socialhub_face::Matcher::load(&bytes)?);
    cache.push((path.to_owned(), m.clone()));
    Ok(m)
}

/// Profile verification: compare the aligned profile face (`profile`, 3×112×112 planar RGB
/// floats) with the aligned live faces (`live`, several such faces back to back) using the
/// pinned SFace model at `model_path`. Returns `{"outcome":"match"|"no_match"|"inconsistent"}`
/// or `{"error":"…"}` (free with `sh_string_free`). No embedding or score leaves this call.
///
/// # Safety
/// `model_path` must be a NUL-terminated string; `profile`/`live` must point to `*_len` floats.
#[no_mangle]
#[cfg(not(target_os = "watchos"))]
pub unsafe extern "C" fn sh_face_compare(
    model_path: *const c_char,
    profile: *const f32,
    profile_len: usize,
    live: *const f32,
    live_len: usize,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<socialhub_face::Outcome> {
        let path = text(model_path, "model_path")?;
        anyhow::ensure!(!profile.is_null() && !live.is_null(), "invalid_face_pixels");
        let profile = std::slice::from_raw_parts(profile, profile_len);
        let live = std::slice::from_raw_parts(live, live_len);
        face_matcher(path)?.compare(profile, live)
    }))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("face_match_panicked")));
    to_c(socialhub_face::result_json(result))
}

/// Loaded face detectors by model path.
#[cfg(not(target_os = "watchos"))]
static FACE_DETECTORS: std::sync::Mutex<Vec<(String, std::sync::Arc<socialhub_face::Detector>)>> =
    std::sync::Mutex::new(Vec::new());

#[cfg(not(target_os = "watchos"))]
fn face_detector(path: &str) -> Result<std::sync::Arc<socialhub_face::Detector>> {
    let mut cache = FACE_DETECTORS
        .lock()
        .map_err(|_| anyhow::anyhow!("face_model_unavailable"))?;
    if let Some((_, d)) = cache.iter().find(|(p, _)| p == path) {
        return Ok(d.clone());
    }
    let bytes = std::fs::read(path).context("face_model_unavailable")?;
    let d = std::sync::Arc::new(socialhub_face::Detector::load(&bytes)?);
    cache.push((path.to_owned(), d.clone()));
    Ok(d)
}

/// A verified person replaces their private picture: does the new one (`new_rgba`, `nw`×`nh`
/// RGBA) clearly show the same person as the verified one (`old_rgba`)? YuNet finds and aligns
/// the face, SFace compares, both on this device, exactly as on the web. Returns
/// `{"outcome":"same"|"different"|"unsure"}` (any failure is `unsure`; free with
/// `sh_string_free`). No embedding or score leaves this call.
///
/// # Safety
/// The paths must be NUL-terminated strings; `old_rgba`/`new_rgba` must point to
/// `ow*oh*4`/`nw*nh*4` bytes.
#[no_mangle]
#[cfg(not(target_os = "watchos"))]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn sh_face_compare_photos(
    detector_path: *const c_char,
    model_path: *const c_char,
    old_rgba: *const u8,
    ow: usize,
    oh: usize,
    new_rgba: *const u8,
    nw: usize,
    nh: usize,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(
        || -> Result<socialhub_face::PhotoOutcome> {
            let detector = face_detector(text(detector_path, "detector_path")?)?;
            let matcher = face_matcher(text(model_path, "model_path")?)?;
            anyhow::ensure!(
                !old_rgba.is_null() && !new_rgba.is_null(),
                "invalid_picture"
            );
            let old = std::slice::from_raw_parts(old_rgba, ow * oh * 4);
            let new = std::slice::from_raw_parts(new_rgba, nw * nh * 4);
            Ok(matcher.compare_photos(&detector, (old, ow, oh), (new, nw, nh)))
        },
    ))
    .unwrap_or_else(|_| Err(anyhow::anyhow!("face_match_panicked")));
    let outcome = result.unwrap_or(socialhub_face::PhotoOutcome::Unsure);
    to_c(serde_json::json!({"outcome": outcome.as_str()}))
}

/// Base64 helper for Swift tests and callers that move bytes inside JSON.
pub fn b64(bytes: &[u8]) -> String {
    STANDARD.encode(bytes)
}

#[cfg(all(test, not(target_os = "watchos")))]
mod tests {
    use super::*;

    #[test]
    fn face_compare_reports_a_missing_model_as_an_error() {
        let path = CString::new("/nonexistent/face_recognition_sface_2021dec.onnx").unwrap();
        let pixels = vec![0f32; socialhub_face::INPUT];
        let out = unsafe {
            sh_face_compare(
                path.as_ptr(),
                pixels.as_ptr(),
                pixels.len(),
                pixels.as_ptr(),
                pixels.len(),
            )
        };
        let text = unsafe { CStr::from_ptr(out) }.to_str().unwrap().to_owned();
        unsafe { sh_string_free(out) };
        let v: Value = serde_json::from_str(&text).unwrap();
        assert!(
            v["error"]
                .as_str()
                .unwrap()
                .contains("face_model_unavailable"),
            "{v}"
        );
        assert!(v.get("outcome").is_none());
        let none = unsafe { sh_face_compare(ptr::null(), ptr::null(), 0, ptr::null(), 0) };
        let v: Value =
            serde_json::from_str(unsafe { CStr::from_ptr(none) }.to_str().unwrap()).unwrap();
        unsafe { sh_string_free(none) };
        assert!(v["error"].is_string());
    }

    fn call(core: *mut SHCore, op: &str, args: &str) -> Value {
        let op = CString::new(op).unwrap();
        let args = CString::new(args).unwrap();
        unsafe {
            let out = sh_core_call(core, op.as_ptr(), args.as_ptr(), ptr::null(), 0);
            let value = serde_json::from_str(CStr::from_ptr(out).to_str().unwrap()).unwrap();
            sh_string_free(out);
            value
        }
    }

    #[test]
    fn status_and_errors_travel_as_json_envelopes() {
        let url = CString::new("http://127.0.0.1:9/api").unwrap();
        let core = unsafe { sh_core_new(url.as_ptr()) };
        assert!(!core.is_null());
        let status = call(core, "status", "{}");
        assert_eq!(status["ok"], true);
        assert_eq!(status["result"]["signed_in"], false);
        let unknown = call(core, "no_such_op", "{}");
        assert_eq!(unknown, json!({"ok": false, "error": "unknown_op"}));
        let bad = call(core, "status", "not json");
        assert_eq!(bad["error"], "invalid_json");
        unsafe {
            assert!(sh_core_take_journal(core).is_null());
            sh_core_free(core);
        }
    }

    #[test]
    fn a_guest_identity_is_created_offline_and_journaled() {
        let url = CString::new("http://127.0.0.1:9/api").unwrap();
        let core = unsafe { sh_core_new(url.as_ptr()) };
        let started = call(core, "guest_start", r#"{"username":"ari_apple"}"#);
        assert_eq!(started["ok"], true, "{started}");
        assert_eq!(started["result"]["anonymous"], true);
        assert_eq!(
            call(core, "profile", "{}")["result"]["username"],
            "ari_apple"
        );
        unsafe {
            let record = sh_core_take_journal(core);
            assert!(
                !record.is_null(),
                "the identity must be journaled before any network use"
            );
            sh_string_free(record);
            let master = sh_core_master(core);
            assert!(!master.is_null());
            sh_string_free(master);
            sh_core_free(core);
        }
    }

    #[test]
    fn generated_avatars_come_from_the_public_signing_key() {
        // docs/specs/generated-avatars.md: the shared vectors, then a guest's own avatar from
        // the signing key in its status (what its connections see without a photo).
        let vectors: Value = serde_json::from_str(include_str!(
            "../../../docs/specs/generated-avatars.vectors.json"
        ))
        .unwrap();
        let zeros = &vectors["vectors"][1];
        assert_eq!(zeros["key"], "0".repeat(64));
        let core = core_for_tests();
        let out = call(
            core,
            "generated_avatar",
            &json!({"key": STANDARD.encode([0u8; 32])}).to_string(),
        );
        assert_eq!(out["result"]["cells"], zeros["cells"]);
        assert_eq!(out["result"]["svg"], zeros["svg"]);
        let marco = vectors["vectors"]
            .as_array()
            .unwrap()
            .iter()
            .find(|v| v["key"] == "736f6369616c6875622d706572736f6e2f6d6172636f");
        let fallback = call(core, "generated_avatar", r#"{"person_id":"marco"}"#);
        assert_eq!(fallback["result"]["svg"], marco.unwrap()["svg"]);

        let status = call(core, "guest_start", r#"{"username":"ava_avatar"}"#);
        let key = status["result"]["account"]["signing_public_key"]
            .as_str()
            .unwrap()
            .to_owned();
        let own = call(core, "generated_avatar", &json!({ "key": key }).to_string());
        let bytes = STANDARD.decode(&key).unwrap();
        assert_eq!(bytes.len(), 32);
        assert_eq!(
            own["result"]["svg"],
            socialhub_client_core::avatar::svg(&socialhub_client_core::avatar::generate(&bytes))
        );
        unsafe { sh_core_free(core) };
    }

    fn core_for_tests() -> *mut SHCore {
        let url = CString::new("http://127.0.0.1:9/api").unwrap();
        unsafe { sh_core_new(url.as_ptr()) }
    }

    #[test]
    fn null_handles_and_strings_fail_cleanly() {
        unsafe {
            assert!(sh_core_new(ptr::null()).is_null());
            let out = sh_core_call(ptr::null_mut(), ptr::null(), ptr::null(), ptr::null(), 0);
            let value: Value = serde_json::from_str(CStr::from_ptr(out).to_str().unwrap()).unwrap();
            assert_eq!(value["error"], "missing_core");
            sh_string_free(out);
            sh_core_free(ptr::null_mut());
        }
    }
}

/// Only an allowlisted endpoint code, HTTP status and elapsed time cross this callback.
#[cfg(not(target_os = "watchos"))]
#[no_mangle]
pub extern "C" fn sh_core_diagnostic_requests(callback: extern "C" fn(u16, u16, u64)) {
    socialhub_client_core::native::set_diagnostic_request_callback(callback);
}
