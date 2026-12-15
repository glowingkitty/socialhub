//! End-to-end encrypted media (images and videos) for chats and private posts.
//!
//! Each file gets a random content key and nonce prefix and is encrypted in 1 MiB chunks
//! (`socialhub_crypto::stream`), so playback can seek and transfers can resume. The *manifest*
//! (object id, key, prefix, sizes, MIME type, plaintext SHA-256, optional preview manifest) is the
//! capability to read a file; it travels only inside an encrypted chat message or post body.
//! The server stores ciphertext chunks and routing metadata. See docs/specs/media.md.
use crate::{decoded, encoded, purpose, text, Client, Request, Transport, PARALLEL_TRANSFERS};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use socialhub_crypto::stream::{self, StreamKey, Zeroizing, CHUNK_SIZE, PREFIX};
use std::collections::{BTreeMap, BTreeSet};

/// Largest plaintext file (matches the server's `MAX_PLAINTEXT`).
pub const MAX_SIZE: u64 = 2 * 1024 * 1024 * 1024;
#[cfg(all(unix, not(target_arch = "wasm32"), not(target_os = "watchos")))]
pub struct ShareFileStage<'a> {
    pub chat: &'a str,
    pub filename: &'a str,
    pub mime: &'a str,
    pub directory: &'a std::path::Path,
    pub expiry: Option<u64>,
}

/// Previews/thumbnails are a single chunk so they arrive first and fast.
pub const MAX_PREVIEW: u64 = CHUNK_SIZE as u64;
/// Feed-size photo variant (≈1280 px).
pub const MAX_FEED: u64 = 3 * CHUNK_SIZE as u64;
/// Full-size video poster (≈2560 px).
pub const MAX_POSTER: u64 = 6 * CHUNK_SIZE as u64;

/// Plaintext for encryption, read chunk by chunk so large videos never sit in memory at once.
pub trait ChunkSource {
    fn size(&self) -> u64;
    /// Fill `buf` with plaintext bytes `[index * CHUNK_SIZE, ...)` (at most `CHUNK_SIZE`).
    fn read_chunk(&mut self, index: u64, buf: &mut Vec<u8>) -> Result<()>;
}
pub struct MemorySource<'a>(pub &'a [u8]);
impl ChunkSource for MemorySource<'_> {
    fn size(&self) -> u64 {
        self.0.len() as u64
    }
    fn read_chunk(&mut self, index: u64, buf: &mut Vec<u8>) -> Result<()> {
        let start = (index as usize) * CHUNK_SIZE;
        let end = (start + CHUNK_SIZE).min(self.0.len());
        buf.clear();
        buf.extend_from_slice(&self.0[start.min(end)..end]);
        Ok(())
    }
}
/// Local cache of *ciphertext* chunks (safe at rest: useless without the manifest key).
pub trait ChunkCache {
    fn get(&mut self, object_id: &str, index: u64) -> Option<Vec<u8>>;
    fn put(&mut self, object_id: &str, index: u64, ciphertext: &[u8]);
}
pub struct NoCache;
impl ChunkCache for NoCache {
    fn get(&mut self, _: &str, _: u64) -> Option<Vec<u8>> {
        None
    }
    fn put(&mut self, _: &str, _: u64, _: &[u8]) {}
}

/// Image and video types by magic bytes. Other files keep using chat attachments.
pub fn media_mime(head: &[u8]) -> Result<&'static str> {
    if let Ok(image) = crate::contact_model::photo_mime(head) {
        return Ok(image);
    }
    if head.len() >= 12 && &head[4..8] == b"ftyp" {
        let brand = &head[8..12];
        return Ok(if brand == b"qt  " {
            "video/quicktime"
        } else {
            "video/mp4"
        });
    }
    if head.starts_with(&[0x1A, 0x45, 0xDF, 0xA3]) {
        return Ok("video/webm");
    }
    anyhow::bail!("unsupported_media_type")
}

/// Maximum duration of a post clip, in 16 kHz mono samples.
const POST_AUDIO_SAMPLES: usize = 180 * 16_000;

/// Validate the canonical metadata-free PCM layout before it can enter the post media pipeline.
fn post_audio_duration_ms(bytes: &[u8]) -> Result<u64> {
    let len = bytes.len();
    ensure!(
        (46..=44 + POST_AUDIO_SAMPLES * 2).contains(&len)
            && len.is_multiple_of(2)
            && &bytes[..4] == b"RIFF"
            && bytes[4..8] == (len as u32 - 8).to_le_bytes()
            && &bytes[8..16] == b"WAVEfmt "
            && bytes[16..36] == [16, 0, 0, 0, 1, 0, 1, 0, 128, 62, 0, 0, 0, 125, 0, 0, 2, 0, 16, 0]
            && &bytes[36..40] == b"data"
            && bytes[40..44] == (len as u32 - 44).to_le_bytes(),
        "invalid_post_audio"
    );
    Ok(((len as u64 - 44) / 2).div_ceil(16))
}

/// Keep the author's editable transcript with the same encrypted clip as its timing data.
pub fn attach_post_transcript(manifest: &mut Value, transcript: &Value) -> Result<()> {
    let duration = manifest["duration_ms"]
        .as_u64()
        .context("invalid_post_audio")? as f64
        / 1_000.0;
    let text = transcript["text"].as_str().context("invalid_post_audio")?;
    ensure!(
        text.chars().count() <= crate::MAX_POST_TEXT && transcript.to_string().len() <= 128 * 1024,
        "invalid_post_audio"
    );
    let lang = transcript["lang"]
        .as_str()
        .filter(|value| value.len() <= 32);
    let mut previous = 0.0;
    // Signed post metadata accepts integers. Keep time in milliseconds until display.
    let words = transcript["words"]
        .as_array()
        .filter(|words| words.len() <= crate::MAX_POST_TEXT)
        .and_then(|words| {
            words
                .iter()
                .map(|word| {
                    let start = word["start"].as_f64()?;
                    let end = word["end"].as_f64()?;
                    let word = word["word"]
                        .as_str()
                        .filter(|s| !s.is_empty() && s.len() <= 256)?;
                    if start < previous || end <= start || end > duration + 0.1 {
                        return None;
                    }
                    previous = start;
                    let start_ms = (start * 1_000.0).round() as u64;
                    let end_ms = ((end * 1_000.0).round() as u64).max(start_ms + 1);
                    Some(json!({"word":word,"start_ms":start_ms,"end_ms":end_ms}))
                })
                .collect::<Option<Vec<_>>>()
        });
    manifest["transcript"] = json!({"text": text, "lang": lang, "words": words});
    Ok(())
}

/// A photo or video: the only media an outside image check may ever see.
pub fn checked_visual(manifest: &Value) -> bool {
    manifest["mime"]
        .as_str()
        .is_some_and(|mime| mime.starts_with("image/") || mime.starts_with("video/"))
}

pub fn post_audio_display_transcript(manifest: &Value) -> Value {
    let transcript = &manifest["transcript"];
    if transcript.is_null() {
        return Value::Null;
    }
    let words = transcript["words"].as_array().map(|words| {
        words
            .iter()
            .filter_map(|word| {
                let start = word["start_ms"].as_u64()? as f64 / 1_000.0;
                let end = word["end_ms"].as_u64()? as f64 / 1_000.0;
                Some(json!({"word":word["word"].as_str()?,"start":start,"end":end}))
            })
            .collect::<Vec<_>>()
    });
    json!({"text":transcript["text"],"lang":transcript["lang"],"words":words})
}

/// Chat files and voice messages (`chat_file`) may be any type; the rest must be a photo or video.
fn sniff(scope: &str, head: &[u8]) -> Result<&'static str> {
    match media_mime(head) {
        Err(_) if scope == "chat_file" => Ok("application/octet-stream"),
        other => other,
    }
}

fn context(object_id: &str, scope: &str, chat: Option<&str>, size: u64) -> Value {
    purpose(
        "media",
        json!({"object_id":object_id,"purpose_scope":scope,"conversation_id":chat,"size":size,"chunk_count":stream::chunk_count(size)}),
    )
}
fn stream_key(manifest: &Value) -> Result<StreamKey> {
    let key = Zeroizing::new(decoded(&manifest["key"])?);
    let prefix = decoded(&manifest["prefix"])?;
    StreamKey::new(&key, &prefix, &manifest["context"])
}
/// Drawing JSON stays inside the encrypted message or private post manifest.
pub fn attach_drawing(manifest: &mut Value, drawing: &Value) -> Result<()> {
    if drawing.is_null() {
        return Ok(());
    }
    let encoded = drawing.as_str().context("invalid_drawing")?;
    ensure!(
        encoded.len() <= 192 * 1024
            && manifest["mime"]
                .as_str()
                .is_some_and(|mime| mime.starts_with("image/")),
        "invalid_drawing"
    );
    let vectors: Value = serde_json::from_str(encoded).context("invalid_drawing")?;
    ensure!(
        vectors["version"] == 1 && vectors["strokes"].as_array().is_some_and(|v| !v.is_empty()),
        "invalid_drawing"
    );
    manifest["drawing"] = drawing.clone();
    Ok(())
}

fn drawing_context(author: &Value, post: &str, media: &Value) -> Value {
    purpose(
        "post-drawing",
        json!({"author_id":author,"post_id":post,"object_id":media}),
    )
}

/// Public readers get the flattened image. The author's existing account key protects
/// the editable source, including on the author's other devices.
pub(crate) fn seal_public_drawings(
    body: &mut Value,
    master: &Value,
    author: &Value,
    post: &str,
) -> Result<()> {
    // `get_mut`, not `body["media"]`: indexing would add `"media": null` to text-only posts.
    for item in body
        .get_mut("media")
        .and_then(Value::as_array_mut)
        .into_iter()
        .flatten()
    {
        let Some(fields) = item.as_object_mut() else {
            continue;
        };
        fields.remove("author_drawing");
        let Some(drawing) = fields.remove("drawing") else {
            continue;
        };
        let encoded = drawing.as_str().context("invalid_drawing")?;
        let key = Zeroizing::new(decoded(master)?);
        let object = fields.get("object_id").context("invalid_media_manifest")?;
        let sealed = socialhub_crypto::seal_bytes(
            &key,
            encoded.as_bytes(),
            &drawing_context(author, post, object),
        )?;
        fields.insert("author_drawing".into(), sealed);
    }
    Ok(())
}

pub(crate) fn open_public_drawings(
    body: &mut Value,
    master: Option<&Value>,
    author: &Value,
    post: &str,
) {
    // `get_mut`, not `body["media"]`: indexing would add `"media": null` to text-only posts.
    for item in body
        .get_mut("media")
        .and_then(Value::as_array_mut)
        .into_iter()
        .flatten()
    {
        let Some(fields) = item.as_object_mut() else {
            continue;
        };
        fields.remove("drawing");
        let Some(sealed) = fields.remove("author_drawing") else {
            continue;
        };
        let Some(master) = master else { continue };
        let Some(object) = fields.get("object_id") else {
            continue;
        };
        let Ok(key) = decoded(master).map(Zeroizing::new) else {
            continue;
        };
        let Ok(opened) =
            socialhub_crypto::open_bytes(&key, &sealed, &drawing_context(author, post, object))
        else {
            continue;
        };
        if let Ok(drawing) = std::str::from_utf8(&opened) {
            fields.insert("drawing".into(), json!(drawing));
        }
    }
}

/// Check a manifest received from another person before using it.
pub fn validate_manifest(m: &Value) -> Result<()> {
    ensure!(
        m["v"] == 1 && m["kind"] == "media",
        "invalid_media_manifest"
    );
    uuid::Uuid::parse_str(text(&m["object_id"])?).context("invalid_media_manifest")?;
    let size = m["size"].as_u64().context("invalid_media_manifest")?;
    ensure!(
        size <= MAX_SIZE
            && m["chunk_size"] == CHUNK_SIZE
            && m["chunk_count"] == stream::chunk_count(size)
            && decoded(&m["key"])?.len() == 32
            && decoded(&m["prefix"])?.len() == PREFIX
            && text(&m["sha256"])?.len() == 64
            && m["context"]["object_id"] == m["object_id"]
            && m["context"]["size"] == size,
        "invalid_media_manifest"
    );
    if !m["preview"].is_null() {
        validate_manifest(&m["preview"])?;
        ensure!(
            m["preview"]["size"].as_u64() <= Some(MAX_PREVIEW),
            "invalid_media_manifest"
        );
    }
    if !m["document"].is_null() {
        let document = &m["document"];
        ensure!(
            m["scope"] == "post"
                && m["mime"] == "image/jpeg"
                && document["scope"] == "post"
                && document["document"].is_null()
                && document["size"].as_u64().is_some_and(
                    |size| size > 0 && size <= crate::media_meta::files::MAX_DOCUMENT_BYTES
                )
                && document["filename"]
                    .as_str()
                    .is_some_and(valid_document_filename),
            "invalid_document_attachment"
        );
        validate_manifest(document)?;
    }
    // Photo variants (feed size; a video's full-size poster), each its own encrypted object.
    for (field, max) in [("feed", MAX_FEED), ("poster", MAX_POSTER)] {
        if !m[field].is_null() {
            validate_manifest(&m[field])?;
            ensure!(
                m[field]["size"].as_u64() <= Some(max),
                "invalid_media_manifest"
            );
        }
    }
    Ok(())
}
pub fn valid_document_filename(name: &str) -> bool {
    !name.is_empty()
        && name.chars().count() <= 120
        && !name.starts_with('.')
        && !name
            .chars()
            .any(|c| c.is_control() || ['/', '\\', ':', '"'].contains(&c))
}

/// Every object id a manifest makes readable (the file and its preview).
pub fn object_ids(m: &Value) -> Vec<String> {
    let mut ids = vec![];
    if let Some(id) = m["object_id"].as_str() {
        ids.push(id.to_owned());
    }
    for field in ["preview", "feed", "poster", "document"] {
        if let Some(id) = m[field]["object_id"].as_str() {
            ids.push(id.to_owned());
        }
    }
    for k in m["keyframes"].as_array().into_iter().flatten() {
        if let Some(id) = k["object_id"].as_str() {
            ids.push(id.to_owned());
        }
    }
    ids
}

/// Decrypt chunk `index` and check its plaintext length.
fn open_chunk(manifest: &Value, index: u64, ciphertext: &[u8]) -> Result<Zeroizing<Vec<u8>>> {
    let chunks = manifest["chunk_count"]
        .as_u64()
        .context("invalid_media_manifest")?;
    let plain = stream_key(manifest)?.open(index, index + 1 == chunks, ciphertext)?;
    let size = manifest["size"].as_u64().unwrap();
    let expected = if index + 1 < chunks {
        CHUNK_SIZE as u64
    } else {
        size - (chunks - 1) * CHUNK_SIZE as u64
    };
    ensure!(plain.len() as u64 == expected, "chunk_integrity_failed");
    Ok(plain)
}

impl<T: Transport> Client<T> {
    /// `POST /media` for a manifest; chat media sent while the chat's disappearing timer is on
    /// carry it as `expires_in`, so the chunks expire with their message.
    fn media_create_body(
        &self,
        manifest: &Value,
        object_id: &str,
        size: u64,
        chunks: u64,
    ) -> Value {
        let mut body = json!({"id":object_id,"purpose":manifest["scope"],"conversation_id":manifest["conversation_id"],"size":stream::ciphertext_size(size),"chunk_count":chunks});
        let scope = manifest["scope"].as_str().unwrap_or_default();
        if let Some(seconds) = self.attachment_expiry(manifest["conversation_id"].as_str(), scope) {
            body["expires_in"] = json!(seconds);
        }
        // Media sync (docs/specs/media-sync.md): the uploading device keeps its original; an
        // own-device copy names the one device it is for.
        if matches!(scope, "chat" | "chat_file") && !self.device_id.is_empty() {
            body["device_id"] = json!(self.device_id);
            if let Some(device) = &self.media_for_device {
                body["for_device"] = json!(device);
            }
        }
        body
    }

    /// Read the source once to fingerprint it and create a manifest with a fresh key.
    /// `scope` is `chat` (with the conversation id) or `post`.
    pub fn prepare_media(
        &mut self,
        source: &mut dyn ChunkSource,
        scope: &str,
        chat: Option<&str>,
        filename: Option<&str>,
    ) -> Result<Value> {
        self.prepare_media_with_mime(source, scope, chat, filename, None)
    }

    pub fn prepare_post_audio(&mut self, data: &[u8]) -> Result<Value> {
        let duration_ms = post_audio_duration_ms(data)?;
        let mut media = self.prepare_media_with_mime(
            &mut MemorySource(data),
            "post",
            None,
            None,
            Some("audio/wav"),
        )?;
        media["duration_ms"] = json!(duration_ms);
        Ok(media)
    }

    fn prepare_media_with_mime(
        &mut self,
        source: &mut dyn ChunkSource,
        scope: &str,
        chat: Option<&str>,
        filename: Option<&str>,
        mime_override: Option<&str>,
    ) -> Result<Value> {
        let identify = |head: &[u8]| match mime_override {
            Some(mime) => Ok(mime),
            None => sniff(scope, head),
        };
        // Guests receive media but cannot send any (the server refuses the upload too).
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(
            matches!(scope, "chat" | "chat_file" | "post" | "profile" | "group"),
            "invalid_media_scope"
        );
        // Chat media, chat files and group photos belong to one conversation.
        ensure!(
            matches!(scope, "chat" | "chat_file" | "group") == chat.is_some(),
            "invalid_media_scope"
        );
        let size = source.size();
        ensure!(size <= MAX_SIZE, "media_too_large_max_2_gib");
        // Files and voice messages in chats (server `limits.chat_file_bytes`).
        ensure!(
            scope != "chat_file" || size <= crate::MAX_CHAT_FILE,
            "413: file_too_large"
        );
        let mut buf = Vec::with_capacity(CHUNK_SIZE);
        let mut hash = Sha256::new();
        for index in 0..stream::chunk_count(size) {
            source.read_chunk(index, &mut buf)?;
            hash.update(&buf);
            if index == 0 {
                let mime = identify(&buf)?;
                // Analysis hook: a future check of private media would run here, *before*
                // encryption. It is intentionally unset; see docs/specs/media.md.
                if let Some(check) = self.media_check {
                    check(&json!({"mime":mime,"size":size,"scope":scope}))?;
                }
            }
        }
        source.read_chunk(0, &mut buf)?;
        let mime = identify(&buf)?;
        let object_id = crate::uid();
        Ok(json!({
            "v": 1, "kind": "media", "object_id": object_id,
            "key": encoded(stream::random_bytes::<32>()),
            "prefix": encoded(stream::random_bytes::<PREFIX>()),
            "context": context(&object_id, scope, chat, size),
            "scope": scope, "conversation_id": chat,
            "size": size, "chunk_size": CHUNK_SIZE, "chunk_count": stream::chunk_count(size),
            "mime": mime, "sha256": format!("{:x}", hash.finalize()),
            "filename": filename, "preview": null,
        }))
    }

    /// Upload (or resume uploading) the encrypted chunks of `manifest`. Chunks the server already
    /// has are skipped; identical re-encryption makes retries safe. Returns the chunks sent.
    pub fn upload_media(&mut self, manifest: &Value, source: &mut dyn ChunkSource) -> Result<u64> {
        ensure!(!self.is_anonymous(), "account_required");
        validate_manifest(manifest)?;
        let size = manifest["size"].as_u64().unwrap();
        ensure!(source.size() == size, "media_source_changed");
        let object_id = text(&manifest["object_id"])?.to_owned();
        let chunks = stream::chunk_count(size);
        // Remember the upload so an interrupted transfer can resume after a restart.
        self.state["media_uploads"][&object_id]["manifest"] = manifest.clone();
        self.persist()?;
        self.post_json(
            "/media",
            self.media_create_body(manifest, &object_id, size, chunks),
        )?;
        let status = self.get(&format!("/media/{object_id}"))?;
        let received: BTreeSet<u64> = status["received"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_u64)
            .collect();
        let key = stream_key(manifest)?;
        let mut buf = Vec::with_capacity(CHUNK_SIZE);
        let mut hash = Sha256::new();
        let mut sent = 0;
        // Up to PARALLEL_TRANSFERS chunks in flight; the server accepts them in any order.
        let mut window = Vec::with_capacity(PARALLEL_TRANSFERS);
        for index in 0..chunks {
            source.read_chunk(index, &mut buf)?;
            hash.update(&buf);
            if received.contains(&index) {
                continue;
            }
            let sealed = key.seal(index, index + 1 == chunks, &buf)?;
            window.push(Request {
                method: "PUT".into(),
                path: format!("/media/{object_id}/chunks/{index}"),
                body: Some(sealed),
                headers: BTreeMap::from([(
                    "Content-Type".into(),
                    "application/octet-stream".into(),
                )]),
                ..Default::default()
            });
            if window.len() == PARALLEL_TRANSFERS || index + 1 == chunks {
                sent += window.len() as u64;
                self.request_many(std::mem::take(&mut window))?;
            }
        }
        if !window.is_empty() {
            sent += window.len() as u64;
            self.request_many(window)?;
        }
        ensure!(
            manifest["sha256"] == format!("{:x}", hash.finalize()),
            "media_source_changed"
        );
        self.post_json(&format!("/media/{object_id}/complete"), json!({}))?;
        if let Some(o) = self.state["media_uploads"].as_object_mut() {
            o.remove(&object_id);
        }
        self.persist()?;
        Ok(sent)
    }
    #[cfg(all(not(target_arch = "wasm32"), not(target_os = "watchos")))]
    pub fn share_upload_identity(&mut self, chat_ids: &[Value]) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        let token = text(&self.token)?.to_owned();
        let mut headers = BTreeMap::new();
        self.device_headers(&mut headers);
        headers.insert("Authorization".into(), format!("Bearer {token}"));
        let expiry: BTreeMap<_, _> = chat_ids
            .iter()
            .filter_map(Value::as_str)
            .filter_map(|id| {
                self.attachment_expiry(Some(id), "chat_file")
                    .map(|seconds| (id, seconds))
            })
            .collect();
        Ok(
            json!({"api_url":self.api_url,"device_id":self.device_id,"headers":headers,"expiry":expiry,"account":self.account["id"]}),
        )
    }

    /// One extension-sized file is cleaned and sealed on disk before handing file-backed
    /// HTTP uploads to the platform. This client has no MLS state and never sends messages.
    #[cfg(all(unix, not(target_arch = "wasm32"), not(target_os = "watchos")))]
    pub fn stage_share_file(&mut self, stage: &ShareFileStage<'_>, bytes: &[u8]) -> Result<Value> {
        ensure!(
            !bytes.is_empty() && bytes.len() as u64 <= crate::media_meta::files::MAX_DOCUMENT_BYTES,
            "share_file_requires_app"
        );
        let clean = Zeroizing::new(crate::media_meta::clean_file(bytes).bytes);
        self.stage_share_source(stage, &mut MemorySource(&clean))
    }

    /// Larger opaque files stream directly from disk. Formats whose metadata may need a
    /// whole-file rewrite use the containing app's existing preparation and upload queue.
    #[cfg(all(unix, not(target_arch = "wasm32"), not(target_os = "watchos")))]
    pub fn stage_large_share_file(
        &mut self,
        stage: &ShareFileStage<'_>,
        source: &mut dyn ChunkSource,
    ) -> Result<Value> {
        ensure!(
            source.size() <= crate::MAX_CHAT_FILE,
            "share_file_requires_app"
        );
        let mut head = Vec::new();
        source.read_chunk(0, &mut head)?;
        ensure!(
            !crate::media_meta::files::is_document(stage.filename, stage.mime, &head)
                && !crate::media_meta::files::may_have_file_metadata(&head[..head.len().min(64)]),
            "share_file_requires_app"
        );
        self.stage_share_source(stage, source)
    }

    #[cfg(all(unix, not(target_arch = "wasm32"), not(target_os = "watchos")))]
    fn stage_share_source(
        &mut self,
        stage: &ShareFileStage<'_>,
        source: &mut dyn ChunkSource,
    ) -> Result<Value> {
        use std::{fs::OpenOptions, io::Write as _, os::unix::fs::OpenOptionsExt as _};
        let manifest =
            self.prepare_media(source, "chat_file", Some(stage.chat), Some(stage.filename))?;
        let size = source.size();
        let chunks = stream::chunk_count(size);
        let id = text(&manifest["object_id"])?;
        let key = stream_key(&manifest)?;
        let mut buf = Vec::with_capacity(CHUNK_SIZE);
        let mut uploads = Vec::new();
        for index in 0..chunks {
            source.read_chunk(index, &mut buf)?;
            let chunk = key.seal(index, index + 1 == chunks, &buf)?;
            let name = format!("{id}-{index}.sealed");
            let mut handle = OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .open(stage.directory.join(&name))?;
            handle.write_all(&chunk)?;
            uploads.push(json!({"name":name,"path":format!("/media/{id}/chunks/{index}")}));
        }
        let mut registration = self.media_create_body(&manifest, id, size, chunks);
        if let Some(seconds) = stage.expiry {
            registration["expires_in"] = json!(seconds);
        }
        self.post_json("/media", registration)?;
        Ok(
            json!({"manifest":manifest,"filename":stage.filename,"mime":stage.mime,"uploads":uploads}),
        )
    }

    /// The app's live core completes or resumes the encrypted upload before advancing MLS.
    /// The same chunk is safe to submit again if the OS finished during this pass.
    #[cfg(all(not(target_arch = "wasm32"), not(target_os = "watchos")))]
    pub fn finish_share_file(
        &mut self,
        manifest: &Value,
        directory: &std::path::Path,
    ) -> Result<()> {
        validate_manifest(manifest)?;
        ensure!(manifest["scope"] == "chat_file", "invalid_media_scope");
        let object_id = text(&manifest["object_id"])?;
        uuid::Uuid::parse_str(object_id)?;
        let status = self.get(&format!("/media/{object_id}"))?;
        if status["status"] == "ready" {
            return Ok(());
        }
        let received: BTreeSet<u64> = status["received"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_u64)
            .collect();
        let chunks = crate::number(&manifest["chunk_count"])?;
        let size = crate::number(&manifest["size"])?;
        for index in 0..chunks {
            if received.contains(&index) {
                continue;
            }
            let file = directory.join(format!("{object_id}-{index}.sealed"));
            let expected = stream::ciphertext_size(size)
                .saturating_sub(index * (CHUNK_SIZE as u64 + stream::TAG as u64))
                .min(CHUNK_SIZE as u64 + stream::TAG as u64);
            ensure!(
                std::fs::metadata(&file)?.len() == expected,
                "invalid_share_chunk"
            );
            self.request(Request {
                method: "PUT".into(),
                path: format!("/media/{object_id}/chunks/{index}"),
                body: Some(std::fs::read(file)?),
                headers: BTreeMap::from([(
                    "Content-Type".into(),
                    "application/octet-stream".into(),
                )]),
                ..Default::default()
            })?;
        }
        self.post_json(&format!("/media/{object_id}/complete"), json!({}))?;
        Ok(())
    }

    /// Upload chunks `first..first+count` of `manifest` (registering the object on the first
    /// call, skipping chunks the server already has) and complete it after the last chunk, so a
    /// platform can show progress between calls: `(chunks done, total, completed)`.
    pub fn upload_media_part(
        &mut self,
        manifest: &Value,
        source: &mut dyn ChunkSource,
        first: u64,
        count: u64,
    ) -> Result<(u64, u64, bool)> {
        ensure!(!self.is_anonymous(), "account_required");
        validate_manifest(manifest)?;
        let size = manifest["size"].as_u64().unwrap();
        ensure!(source.size() == size, "media_source_changed");
        let object_id = text(&manifest["object_id"])?.to_owned();
        let chunks = stream::chunk_count(size);
        if first == 0 {
            self.post_json(
                "/media",
                self.media_create_body(manifest, &object_id, size, chunks),
            )?;
        }
        let status = self.get(&format!("/media/{object_id}"))?;
        if status["status"] == "ready" {
            return Ok((chunks, chunks, true));
        }
        let received: BTreeSet<u64> = status["received"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_u64)
            .collect();
        let key = stream_key(manifest)?;
        let end = (first + count).min(chunks);
        let mut buf = Vec::with_capacity(CHUNK_SIZE);
        let mut window = vec![];
        for index in first..end {
            if received.contains(&index) {
                continue;
            }
            source.read_chunk(index, &mut buf)?;
            window.push(Request {
                method: "PUT".into(),
                path: format!("/media/{object_id}/chunks/{index}"),
                body: Some(key.seal(index, index + 1 == chunks, &buf)?),
                headers: BTreeMap::from([(
                    "Content-Type".into(),
                    "application/octet-stream".into(),
                )]),
                ..Default::default()
            });
            if window.len() == PARALLEL_TRANSFERS {
                self.request_many(std::mem::take(&mut window))?;
            }
        }
        if !window.is_empty() {
            self.request_many(window)?;
        }
        let complete = end == chunks;
        if complete {
            self.post_json(&format!("/media/{object_id}/complete"), json!({}))?;
        }
        Ok((end, chunks, complete))
    }
    /// Remove an upload that is no longer wanted (a removed attachment or a discarded draft).
    pub fn discard_media(&mut self, manifest: &Value) -> Result<()> {
        for id in object_ids(manifest) {
            let _ = self.call("DELETE", &format!("/media/{id}"), None, BTreeMap::new());
        }
        Ok(())
    }
    /// Uploads interrupted before completion (manifest only; the platform supplies the source).
    pub fn pending_media_uploads(&self) -> Vec<Value> {
        self.state["media_uploads"]
            .as_object()
            .map(|o| o.values().map(|v| v["manifest"].clone()).collect())
            .unwrap_or_default()
    }
    pub fn add_post_document(
        &mut self,
        manifest: &mut Value,
        filename: &str,
        bytes: &[u8],
    ) -> Result<()> {
        ensure!(
            manifest["scope"] == "post" && manifest["mime"] == "image/jpeg",
            "invalid_document_attachment"
        );
        ensure!(valid_document_filename(filename), "invalid_filename");
        let document = self.upload_post_document(filename, bytes)?;
        if let Some(id) = manifest["document"]["object_id"].as_str() {
            if document["object_id"] != id {
                self.discard_media(&manifest["document"])?;
            }
        }
        manifest["document"] = document;
        Ok(())
    }

    fn upload_post_document(&mut self, name: &str, bytes: &[u8]) -> Result<Value> {
        use crate::media_meta::files::{is_document, public_document_mime, MAX_DOCUMENT_BYTES};
        ensure!(
            !bytes.is_empty() && bytes.len() as u64 <= MAX_DOCUMENT_BYTES,
            "413: document_too_large"
        );
        ensure!(is_document(name, "", bytes), "unsupported_document");
        let mime = public_document_mime(name, bytes).unwrap_or("application/octet-stream");
        let clean = crate::media_meta::clean_file(bytes).bytes;
        ensure!(
            clean.len() as u64 <= MAX_DOCUMENT_BYTES,
            "413: document_too_large"
        );
        let mut source = MemorySource(&clean);
        let document =
            self.prepare_media_with_mime(&mut source, "post", None, Some(name), Some(mime))?;
        self.upload_media(&document, &mut source)?;
        Ok(document)
    }

    /// Attach an encrypted preview (thumbnail/poster frame made by the platform) to a manifest.
    pub fn add_preview(&mut self, manifest: &mut Value, preview: &[u8]) -> Result<()> {
        ensure!(
            preview.len() as u64 <= MAX_PREVIEW,
            "preview_too_large_max_1_mib"
        );
        let scope = text(&manifest["scope"])?.to_owned();
        let chat = manifest["conversation_id"].as_str().map(str::to_owned);
        let mut source = MemorySource(preview);
        let p = self.prepare_media(&mut source, &scope, chat.as_deref(), None)?;
        self.upload_media(&p, &mut source)?;
        manifest["preview"] = p;
        Ok(())
    }

    /// One decrypted chunk, from the local ciphertext cache or the server.
    pub fn media_chunk(
        &mut self,
        manifest: &Value,
        index: u64,
        cache: &mut dyn ChunkCache,
    ) -> Result<Zeroizing<Vec<u8>>> {
        validate_manifest(manifest)?;
        let chunks = manifest["chunk_count"].as_u64().unwrap();
        ensure!(index < chunks, "invalid_chunk_index");
        let ciphertext = self.fetch_chunks(manifest, &[index], cache)?.remove(0);
        open_chunk(manifest, index, &ciphertext)
    }
    /// Ciphertext of `indices` (cache first; the rest fetched in parallel), in input order.
    fn fetch_chunks(
        &mut self,
        manifest: &Value,
        indices: &[u64],
        cache: &mut dyn ChunkCache,
    ) -> Result<Vec<Vec<u8>>> {
        self.fetch_chunks_at(manifest, indices, cache, "/media")
    }
    /// Chunks from `base`: `/media`, or `/shared/<token>/media` for a post opened by link.
    fn fetch_chunks_at(
        &mut self,
        manifest: &Value,
        indices: &[u64],
        cache: &mut dyn ChunkCache,
        base: &str,
    ) -> Result<Vec<Vec<u8>>> {
        let object_id = text(&manifest["object_id"])?.to_owned();
        let mut out: Vec<Option<Vec<u8>>> =
            indices.iter().map(|i| cache.get(&object_id, *i)).collect();
        let missing: Vec<u64> = indices
            .iter()
            .zip(&out)
            .filter(|(_, c)| c.is_none())
            .map(|(i, _)| *i)
            .collect();
        let responses = self.request_many(
            missing
                .iter()
                .map(|index| Request {
                    method: "GET".into(),
                    path: format!("{base}/{object_id}/chunks/{index}"),
                    ..Default::default()
                })
                .collect(),
        )?;
        let mut fetched = missing.into_iter().zip(responses);
        for (slot, index) in out.iter_mut().zip(indices) {
            if slot.is_none() {
                let (i, response) = fetched.next().context("chunk_integrity_failed")?;
                ensure!(i == *index, "chunk_integrity_failed");
                cache.put(&object_id, i, &response.body);
                *slot = Some(response.body);
            }
        }
        out.into_iter()
            .map(|c| c.context("chunk_integrity_failed"))
            .collect()
    }
    /// Stream the whole file into `sink`, verifying the plaintext SHA-256 at the end. Chunks are
    /// fetched up to PARALLEL_TRANSFERS at a time and decrypted and hashed in order.
    pub fn download_media(
        &mut self,
        manifest: &Value,
        sink: &mut dyn FnMut(&[u8]) -> Result<()>,
        cache: &mut dyn ChunkCache,
    ) -> Result<u64> {
        self.download_media_at(manifest, sink, cache, "/media")
    }
    /// The same post media under fresh keys: the file and each variant (preview, feed size,
    /// poster) are downloaded, decrypted and uploaded again as new objects; keyframes (only
    /// needed for a public check) are dropped. Used when a post becomes private after being
    /// public (the server knew the old keys) and when its share links are revoked (link holders
    /// knew them). On failure the objects uploaded so far are discarded.
    pub fn rekey_media(&mut self, manifest: &Value) -> Result<Value> {
        let mut uploaded: Vec<Value> = vec![];
        let result = self.rekey_media_inner(manifest, "post", None, &mut uploaded);
        if result.is_err() {
            for m in &uploaded {
                let _ = self.discard_media(m);
            }
        }
        result
    }
    /// A post media item under fresh keys for a post made from a draft whose objects cannot be
    /// used as they are (docs/specs/posting.md "Drafts"): like [`Self::rekey_media`], and with
    /// `keep_keyframes` (a public post) the video stills the public check needs are copied too.
    /// On failure the objects uploaded so far are discarded.
    pub fn copy_post_media(&mut self, manifest: &Value, keep_keyframes: bool) -> Result<Value> {
        let mut uploaded: Vec<Value> = vec![];
        let result = self
            .rekey_media_inner(manifest, "post", None, &mut uploaded)
            .and_then(|mut out| {
                if keep_keyframes && manifest["keyframes"].is_array() {
                    let mut frames = vec![];
                    for k in manifest["keyframes"].as_array().into_iter().flatten() {
                        let mut bytes = vec![];
                        self.download_media(
                            k,
                            &mut |b| {
                                bytes.extend_from_slice(b);
                                Ok(())
                            },
                            &mut NoCache,
                        )?;
                        frames.push(bytes);
                    }
                    self.add_keyframes(&mut out, &frames)?;
                    uploaded.extend(out["keyframes"].as_array().cloned().unwrap_or_default());
                }
                Ok(out)
            });
        if result.is_err() {
            for m in &uploaded {
                let _ = self.discard_media(m);
            }
        }
        result
    }
    pub(crate) fn copy_chat_media(&mut self, manifest: &Value, chat: &str) -> Result<Value> {
        let scope = manifest["scope"].as_str().context("invalid_media_scope")?;
        ensure!(matches!(scope, "chat" | "chat_file"), "invalid_media_scope");
        let mut uploaded = vec![];
        let result = self.rekey_media_inner(manifest, scope, Some(chat), &mut uploaded);
        if result.is_err() {
            for object in &uploaded {
                let _ = self.discard_media(object);
            }
        }
        result
    }

    fn rekey_media_inner(
        &mut self,
        manifest: &Value,
        scope: &str,
        chat: Option<&str>,
        uploaded: &mut Vec<Value>,
    ) -> Result<Value> {
        validate_manifest(manifest)?;
        let mut copy = |c: &mut Self, m: &Value| -> Result<Value> {
            let mut bytes = Vec::with_capacity(m["size"].as_u64().unwrap_or(0) as usize);
            c.download_media(
                m,
                &mut |b| {
                    bytes.extend_from_slice(b);
                    Ok(())
                },
                &mut NoCache,
            )?;
            let mut source = MemorySource(&bytes);
            let filename = m["filename"].as_str().map(str::to_owned);
            let mut fresh = if scope == "post" && m["mime"] == "audio/wav" {
                c.prepare_post_audio(&bytes)?
            } else {
                c.prepare_media(&mut source, scope, chat, filename.as_deref())?
            };
            c.upload_media(&fresh, &mut source)?;
            fresh["preview"] = Value::Null;
            uploaded.push(fresh.clone());
            Ok(fresh)
        };
        let mut out = copy(self, manifest)?;
        if scope == "post" && manifest["ai_provenance"].is_object() {
            out["ai_provenance"] = manifest["ai_provenance"].clone();
        }
        for field in ["preview", "feed", "poster"] {
            if manifest[field].is_object() {
                out[field] = copy(self, &manifest[field])?;
            }
        }
        if let Some(filename) = manifest["document"]["filename"].as_str() {
            let mut bytes = Vec::new();
            self.download_media(
                &manifest["document"],
                &mut |b| {
                    bytes.extend_from_slice(b);
                    Ok(())
                },
                &mut NoCache,
            )?;
            let mut document = self.upload_post_document(filename, &bytes)?;
            if manifest["document"]["pages"].is_u64() {
                document["pages"] = manifest["document"]["pages"].clone();
            }
            uploaded.push(document.clone());
            out["document"] = document;
        }
        for (key, value) in manifest.as_object().into_iter().flatten() {
            // Display metadata (dimensions, duration, alt text…) carries over unchanged.
            if !out.as_object().is_some_and(|o| o.contains_key(key)) && key != "keyframes" {
                out[key] = value.clone();
            }
        }
        Ok(out)
    }
    /// The upload-time AI-generated check of one media item of a PUBLIC draft (the server sees
    /// public media anyway): `{ai, ai_generated?}` or `{ai: null}` when the check could not run.
    /// Never call it for Met or close-friends media; their keys stay on this device.
    pub fn media_ai_check(&mut self, manifest: &Value) -> Result<Value> {
        validate_manifest(manifest)?;
        ensure!(manifest["scope"] == "post", "invalid_media_scope");
        // Only photos and video frames are ever checked by a provider; audio clips never leave
        // the device for a check (owner decision, 11 Dec 2026; posting.md "Audio clips").
        ensure!(checked_visual(manifest), "media_ai_check_visual_only");
        let mut manifest = manifest.clone();
        if let Some(fields) = manifest.as_object_mut() {
            fields.remove("drawing");
            fields.remove("document");
        }
        self.post_json("/media/ai-check", json!({ "manifest": manifest }))
    }
    /// `download_media` from another route (a post opened by share link: posting.rs).
    pub(crate) fn download_media_at(
        &mut self,
        manifest: &Value,
        sink: &mut dyn FnMut(&[u8]) -> Result<()>,
        cache: &mut dyn ChunkCache,
        base: &str,
    ) -> Result<u64> {
        validate_manifest(manifest)?;
        let mut hash = Sha256::new();
        let mut total = 0;
        let indices: Vec<u64> = (0..manifest["chunk_count"].as_u64().unwrap()).collect();
        for window in indices.chunks(PARALLEL_TRANSFERS) {
            let ciphertexts = self.fetch_chunks_at(manifest, window, cache, base)?;
            for (index, ciphertext) in window.iter().zip(ciphertexts) {
                let chunk = open_chunk(manifest, *index, &ciphertext)?;
                hash.update(&chunk[..]);
                sink(&chunk)?;
                total += chunk.len() as u64;
            }
        }
        ensure!(
            manifest["sha256"] == format!("{:x}", hash.finalize()),
            "media_integrity_failed"
        );
        Ok(total)
    }

    /// Seek: decrypt only the chunks covering `[offset, offset + len)`.
    pub fn read_media_range(
        &mut self,
        manifest: &Value,
        offset: u64,
        len: u64,
        cache: &mut dyn ChunkCache,
    ) -> Result<Vec<u8>> {
        validate_manifest(manifest)?;
        let size = manifest["size"].as_u64().unwrap();
        ensure!(offset <= size, "range_outside_media");
        let end = (offset + len).min(size);
        let mut out = Vec::with_capacity((end - offset) as usize);
        if end == offset {
            return Ok(out);
        }
        let c = CHUNK_SIZE as u64;
        let indices: Vec<u64> = (offset / c..end.div_ceil(c)).collect();
        let mut ciphertexts = vec![];
        for window in indices.chunks(PARALLEL_TRANSFERS) {
            ciphertexts.extend(self.fetch_chunks(manifest, window, cache)?);
        }
        for (index, ciphertext) in indices.into_iter().zip(ciphertexts) {
            let chunk = open_chunk(manifest, index, &ciphertext)?;
            let start = index * c;
            let from = offset.saturating_sub(start) as usize;
            let to = ((end - start) as usize).min(chunk.len());
            if from < to {
                out.extend_from_slice(&chunk[from..to]);
            }
        }
        Ok(out)
    }
    /// Attach a photo variant as its own encrypted object: `feed` (≈1280 px) or, for a video,
    /// `poster` (the full-size poster frame).
    pub fn add_variant(&mut self, manifest: &mut Value, field: &str, bytes: &[u8]) -> Result<()> {
        let max = match field {
            "feed" => MAX_FEED,
            "poster" => MAX_POSTER,
            _ => anyhow::bail!("invalid_media_variant"),
        };
        ensure!(bytes.len() as u64 <= max, "media_variant_too_large");
        // A variant lives where its file lives: a chat's variants are chat media (members only,
        // expiring with the chat's media), a post's are post media.
        let scope = text(&manifest["scope"])?.to_owned();
        let chat = manifest["conversation_id"].as_str().map(str::to_owned);
        let mut source = MemorySource(bytes);
        let p = self.prepare_media(&mut source, &scope, chat.as_deref(), None)?;
        ensure!(
            p["mime"].as_str().is_some_and(|m| m.starts_with("image/")),
            "media_variant_must_be_an_image"
        );
        self.upload_media(&p, &mut source)?;
        manifest[field] = p;
        Ok(())
    }
    /// Attach (append) up to eight keyframes of a video (still images the platform extracted) so a
    /// public video can be checked against the guidelines without decoding video.
    pub fn add_keyframes(&mut self, manifest: &mut Value, frames: &[Vec<u8>]) -> Result<()> {
        let mut out: Vec<Value> = manifest["keyframes"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        ensure!(out.len() + frames.len() <= 8, "too_many_keyframes");
        for frame in frames {
            ensure!(
                frame.len() as u64 <= MAX_PREVIEW,
                "preview_too_large_max_1_mib"
            );
            let mut source = MemorySource(frame);
            let p = self.prepare_media(&mut source, "post", None, None)?;
            ensure!(
                p["mime"].as_str().is_some_and(|m| m.starts_with("image/")),
                "keyframe_must_be_an_image"
            );
            self.upload_media(&p, &mut source)?;
            out.push(p);
        }
        manifest["keyframes"] = json!(out);
        Ok(())
    }
    /// The preview, which clients show before fetching the full file.
    pub fn media_preview(
        &mut self,
        manifest: &Value,
        cache: &mut dyn ChunkCache,
    ) -> Result<Option<Vec<u8>>> {
        validate_manifest(manifest)?;
        if manifest["preview"].is_null() {
            return Ok(None);
        }
        let mut out = vec![];
        self.download_media(
            &manifest["preview"].clone(),
            &mut |b| {
                out.extend_from_slice(b);
                Ok(())
            },
            cache,
        )?;
        Ok(Some(out))
    }

    /// The CLI's single-file chat media (`media send`): the manifest is the MLS-encrypted
    /// message text. The apps send `send_chat_media` (photos and videos with their sizes).
    pub fn send_chat_media_file(&mut self, chat_id: &str, manifest: &Value) -> Result<Value> {
        validate_manifest(manifest)?;
        let body = serde_json::to_string(&json!({"media":manifest}))?;
        self.send_chat(chat_id, &body)
    }
    /// The media manifest inside a CLI chat media message (`send_chat_media_file`).
    pub fn chat_media_manifest(&mut self, chat_id: &str, message_id: &str) -> Result<Value> {
        let history = self.history(chat_id)?;
        let message = history
            .as_array()
            .context("invalid_history")?
            .iter()
            .find(|m| m["id"] == message_id)
            .context("message_not_found")?;
        let body: Value =
            serde_json::from_str(text(&message["body"]["text"])?).context("not_media")?;
        let manifest = body["media"].clone();
        validate_manifest(&manifest)?;
        ensure!(
            manifest["conversation_id"] == chat_id,
            "invalid_media_manifest"
        );
        Ok(manifest)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(all(unix, not(target_arch = "wasm32"), not(target_os = "watchos")))]
    #[test]
    fn background_share_stages_ciphertext_and_finishes_after_a_partial_transfer() {
        use crate::Response;
        struct Relay {
            calls: Vec<Request>,
            received: Vec<u64>,
        }
        impl Transport for Relay {
            fn request(&mut self, request: Request) -> Result<Response> {
                let response = if request.method == "GET" {
                    json!({"status":"uploading","received":self.received})
                } else {
                    json!({})
                };
                self.calls.push(request);
                Ok(Response::json(200, response))
            }
        }

        let bytes = vec![b'x'; CHUNK_SIZE + 12];
        struct TempFolder(std::path::PathBuf);
        impl Drop for TempFolder {
            fn drop(&mut self) {
                let _ = std::fs::remove_dir_all(&self.0);
            }
        }
        let folder = TempFolder(std::env::temp_dir().join(crate::uid()));
        std::fs::create_dir(&folder.0).unwrap();
        let relay = Relay {
            calls: vec![],
            received: vec![],
        };
        let mut client = Client::new("https://example.test/api", relay).unwrap();
        let stage = ShareFileStage {
            chat: "chat",
            filename: "sample.txt",
            mime: "text/plain",
            directory: &folder.0,
            expiry: None,
        };
        let staged = client.stage_share_file(&stage, &bytes).unwrap();
        let manifest = &staged["manifest"];
        let id = manifest["object_id"].as_str().unwrap();
        let key = stream_key(manifest).unwrap();
        let first = std::fs::read(folder.0.join(format!("{id}-0.sealed"))).unwrap();
        let last = std::fs::read(folder.0.join(format!("{id}-1.sealed"))).unwrap();
        assert_ne!(&first[..32], &bytes[..32]);
        assert_eq!(
            key.open(0, false, &first).unwrap().as_slice(),
            &bytes[..CHUNK_SIZE]
        );
        assert_eq!(
            key.open(1, true, &last).unwrap().as_slice(),
            &bytes[CHUNK_SIZE..]
        );
        client.transport.received = vec![0];
        client.finish_share_file(manifest, &folder.0).unwrap();
        let requests = &client.transport.calls;
        assert_eq!(requests.len(), 4);
        assert_eq!(requests[0].path, "/media");
        assert_eq!(requests[2].path, format!("/media/{id}/chunks/1"));
        assert_eq!(requests[2].body.as_deref(), Some(last.as_slice()));
        assert_eq!(requests[3].path, format!("/media/{id}/complete"));
    }

    #[test]
    fn audio_is_never_sent_to_the_image_check() {
        assert!(checked_visual(&json!({"mime": "image/jpeg"})));
        assert!(checked_visual(&json!({"mime": "video/mp4"})));
        assert!(!checked_visual(&json!({"mime": "audio/wav"})));
        assert!(!checked_visual(&json!({})));
    }

    #[test]
    fn post_audio_preserves_fractional_timings_in_signed_metadata() {
        let mut clip = json!({"duration_ms":2345});
        let transcript =
            json!({"text":"test","lang":"en","words":[{"word":"test","start":0.123,"end":0.789}]});
        attach_post_transcript(&mut clip, &transcript).unwrap();
        assert!(socialhub_crypto::canonical(&clip).is_ok());
        assert_eq!(clip["transcript"]["words"][0]["start_ms"], 123);
        assert_eq!(post_audio_display_transcript(&clip), transcript);
    }
    #[test]
    fn a_public_text_post_keeps_its_body_without_media() {
        // The server refuses a public body with keys beyond text, location and media; a
        // text-only post must not gain an empty "media" key on the way.
        let master = json!(encoded([17; 32]));
        let mut body = json!({"text":"Public canal meetup."});
        seal_public_drawings(&mut body, &master, &json!("author"), "post").unwrap();
        assert_eq!(body, json!({"text":"Public canal meetup."}));
        open_public_drawings(&mut body, Some(&master), &json!("author"), "post");
        assert_eq!(body, json!({"text":"Public canal meetup."}));
    }
    #[test]
    fn public_drawings_are_recoverable_only_for_the_author_and_original_post() {
        let master = json!(encoded([17; 32]));
        let author = json!("author");
        let drawing = json!(
            r##"{"version":1,"strokes":[{"color":"#e32f49","width":0.012,"points":[{"x":0.2,"y":0.3}]}]}"##
        );
        let mut body = json!({"media":[{"object_id":"photo","mime":"image/jpeg"}]});
        attach_drawing(&mut body["media"][0], &drawing).unwrap();
        seal_public_drawings(&mut body, &master, &author, "post").unwrap();
        assert!(!body.to_string().contains("e32f49"));
        assert!(body["media"][0]["author_drawing"].is_object());

        let mut guest = body.clone();
        open_public_drawings(&mut guest, None, &author, "post");
        assert!(guest["media"][0]["drawing"].is_null());
        let mut wrong_post = body.clone();
        open_public_drawings(&mut wrong_post, Some(&master), &author, "other");
        assert!(wrong_post["media"][0]["drawing"].is_null());

        open_public_drawings(&mut body, Some(&master), &author, "post");
        assert_eq!(body["media"][0]["drawing"], drawing);
        assert!(body["media"][0]["author_drawing"].is_null());
    }

    #[test]
    fn media_types_and_ranges() {
        assert_eq!(
            media_mime(b"\x00\x00\x00\x18ftypmp42rest").unwrap(),
            "video/mp4"
        );
        assert_eq!(
            media_mime(b"\x00\x00\x00\x14ftypqt  rest").unwrap(),
            "video/quicktime"
        );
        assert_eq!(
            media_mime(&[0x1A, 0x45, 0xDF, 0xA3, 1]).unwrap(),
            "video/webm"
        );
        assert_eq!(media_mime(&[0xFF, 0xD8, 0xFF, 0xE0]).unwrap(), "image/jpeg");
        assert!(media_mime(b"%PDF-1.7").is_err());
        let data: Vec<u8> = (0..(CHUNK_SIZE * 2 + 10)).map(|i| i as u8).collect();
        let mut s = MemorySource(&data);
        let mut buf = vec![];
        s.read_chunk(2, &mut buf).unwrap();
        assert_eq!(buf.len(), 10);
    }
}
