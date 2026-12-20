//! wasm-bindgen glue: a synchronous XHR transport supplied by the worker and the `WebCore` class.
use crate::Session;
use anyhow::{ensure, Result};
use js_sys::{Function, Reflect, Uint8Array};
use serde_json::Value;
use socialhub_client_core::{Request, Response, Transport};
use wasm_bindgen::prelude::*;

const LIMIT: usize = 16 * 1024 * 1024;

/// `request(method, url, headersJson, body?) -> {status, type, body: Uint8Array}`, implemented
/// by the worker with a synchronous `XMLHttpRequest` (no redirects to other hosts, no cookies).
#[derive(Clone)]
pub struct JsTransport {
    base: String,
    request: Function,
}
impl Transport for JsTransport {
    fn request(&mut self, r: Request) -> Result<Response> {
        ensure!(
            r.path.starts_with('/') && !r.path.starts_with("//") && !r.path.contains('#'),
            "invalid_request_path"
        );
        let mut url = url::Url::parse(&format!("{}{}", self.base, r.path))?;
        if !r.query.is_empty() {
            url.query_pairs_mut().extend_pairs(&r.query);
        }
        let mut headers = r.headers.clone();
        let body: JsValue = if let Some(json) = &r.json {
            headers.insert("Content-Type".into(), "application/json".into());
            Uint8Array::from(serde_json::to_vec(json)?.as_slice()).into()
        } else if let Some(bytes) = &r.body {
            Uint8Array::from(bytes.as_slice()).into()
        } else {
            JsValue::UNDEFINED
        };
        let args = js_sys::Array::of4(
            &JsValue::from_str(&r.method),
            &JsValue::from_str(url.as_str()),
            &JsValue::from_str(&serde_json::to_string(&headers)?),
            &body,
        );
        let out = Reflect::apply(&self.request, &JsValue::NULL, &args)
            .map_err(|_| anyhow::anyhow!("transport_failed"))?;
        let status = Reflect::get(&out, &"status".into())
            .ok()
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0) as u16;
        ensure!(status != 0, "transport_failed");
        let kind = Reflect::get(&out, &"type".into())
            .ok()
            .and_then(|v| v.as_string())
            .unwrap_or_default();
        let bytes = Reflect::get(&out, &"body".into()).unwrap_or(JsValue::UNDEFINED);
        let body = if bytes.is_undefined() || bytes.is_null() {
            vec![]
        } else {
            Uint8Array::new(&bytes).to_vec()
        };
        ensure!(body.len() <= LIMIT, "response_too_large");
        let json = if kind.starts_with("application/json") && !body.is_empty() {
            Some(serde_json::from_slice(&body)?)
        } else {
            None
        };
        Ok(Response { status, json, body })
    }
}

fn now_ms() -> u64 {
    js_sys::Date::now() as u64
}
fn fail(e: anyhow::Error) -> JsValue {
    // `{:#}` keeps the context chain ("journal_write_failed_reload_required: …").
    JsValue::from_str(&format!("{e:#}"))
}
fn parse(s: &str) -> Result<Value, JsValue> {
    serde_json::from_str(s).map_err(|_| JsValue::from_str("invalid_json"))
}

/// QR codes from `qr_material` (docs/specs/offline-qr.md), with no core: the app's small QR
/// worker calls this while the main core worker may be blocked on the network.
#[wasm_bindgen(js_name = qrCodes)]
pub fn qr_codes(material: &str, now_ms: f64, count: usize) -> Result<String, JsValue> {
    socialhub_client_core::qr_codes::codes_from_material(&parse(material)?, now_ms as i64, count)
        .map(|v| v.to_string())
        .map_err(fail)
}

#[wasm_bindgen]
pub struct WebCore(Session<JsTransport>);

#[wasm_bindgen]
impl WebCore {
    #[wasm_bindgen(constructor)]
    pub fn new(api_url: &str, request: Function) -> Result<WebCore, JsValue> {
        let transport = JsTransport {
            base: api_url.trim_end_matches('/').into(),
            request,
        };
        Session::new(api_url, transport, now_ms)
            .map(WebCore)
            .map_err(fail)
    }
    /// Reopen the device from its journal record (JSON) with the master key (base64).
    pub fn restore(&mut self, record: &str, master: &str) -> Result<String, JsValue> {
        let record = parse(record)?;
        self.0
            .restore(&record, &Value::String(master.into()))
            .map(|v| v.to_string())
            .map_err(fail)
    }
    /// One core operation; `args` and the result are JSON. `bytes` carries a photo.
    pub fn call(
        &mut self,
        op: &str,
        args: &str,
        bytes: Option<Vec<u8>>,
    ) -> Result<String, JsValue> {
        let args = parse(args)?;
        self.0
            .call(op, &args, bytes.as_deref())
            .map(|v| v.to_string())
            .map_err(fail)
    }
    #[wasm_bindgen(js_name = contactPhoto)]
    pub fn contact_photo(&mut self, id: &str) -> Result<Vec<u8>, JsValue> {
        self.0.contact_photo(id).map_err(fail)
    }
    #[wasm_bindgen(js_name = postMedia)]
    pub fn post_media(&mut self, post: &str, index: usize, part: &str) -> Result<Vec<u8>, JsValue> {
        self.0.post_media(post, index, part).map_err(fail)
    }
    #[wasm_bindgen(js_name = profileImage)]
    pub fn profile_image(
        &mut self,
        person: &str,
        kind: &str,
        size: &str,
    ) -> Result<Vec<u8>, JsValue> {
        self.0.profile_image(person, kind, size).map_err(fail)
    }
    #[wasm_bindgen(js_name = profileBackground)]
    pub fn profile_background(
        &mut self,
        person: &str,
        kind: &str,
        size: &str,
    ) -> Result<Vec<u8>, JsValue> {
        self.0.profile_background(person, kind, size).map_err(fail)
    }
    #[wasm_bindgen(js_name = groupPhoto)]
    pub fn group_photo(&mut self, chat: &str, size: &str) -> Result<Vec<u8>, JsValue> {
        self.0.group_photo(chat, size).map_err(fail)
    }
    #[wasm_bindgen(js_name = chatMedia)]
    pub fn chat_media(
        &mut self,
        chat: &str,
        message: &str,
        index: usize,
        part: &str,
    ) -> Result<Vec<u8>, JsValue> {
        self.0.chat_media(chat, message, index, part).map_err(fail)
    }
    #[wasm_bindgen(js_name = chatSticker)]
    pub fn chat_sticker(
        &mut self,
        chat: &str,
        message: &str,
        part: &str,
    ) -> Result<Vec<u8>, JsValue> {
        self.0.chat_sticker(chat, message, part).map_err(fail)
    }
    #[wasm_bindgen(js_name = stickerBytes)]
    pub fn sticker_bytes(&mut self, id: &str, part: &str) -> Result<Vec<u8>, JsValue> {
        self.0.sticker_bytes(id, part).map_err(fail)
    }
    #[wasm_bindgen(js_name = draftMedia)]
    pub fn draft_media(&mut self, handle: &str, part: &str) -> Result<Vec<u8>, JsValue> {
        self.0.draft_media(handle, part).map_err(fail)
    }
    #[wasm_bindgen(js_name = telegramStickerFile)]
    pub fn telegram_sticker_file(
        &mut self,
        file_id: &str,
        ticket: &str,
    ) -> Result<Vec<u8>, JsValue> {
        self.0.telegram_sticker_file(file_id, ticket).map_err(fail)
    }
    #[wasm_bindgen(js_name = chatBackupFile)]
    pub fn chat_backup_file(&mut self) -> Result<Vec<u8>, JsValue> {
        self.0.chat_backup_file().map_err(fail)
    }
    #[wasm_bindgen(js_name = chatFile)]
    pub fn chat_file(&mut self, chat: &str, message: &str) -> Result<Vec<u8>, JsValue> {
        self.0.chat_file(chat, message).map_err(fail)
    }

    /// The encrypted record to commit before answering, if the core wrote one.
    #[wasm_bindgen(js_name = takeJournal)]
    pub fn take_journal(&self) -> Option<String> {
        self.0.take_journal().map(|v| v.to_string())
    }
    /// Base64 master key (only to wrap it under the worker's non-extractable device key).
    pub fn master(&self) -> Option<String> {
        self.0.master().as_str().map(str::to_owned)
    }
}

/// Bounded, seekable reads from the original File in the worker. Large videos are never copied
/// into a single WASM allocation.
struct OriginalFile {
    blob: web_sys::Blob,
    reader: web_sys::FileReaderSync,
    offset: u64,
    size: u64,
}

impl std::io::Read for OriginalFile {
    fn read(&mut self, out: &mut [u8]) -> std::io::Result<usize> {
        let count = self
            .size
            .saturating_sub(self.offset)
            .min(out.len() as u64)
            .min(1024 * 1024);
        if count == 0 {
            return Ok(0);
        }
        let end = self.offset + count;
        let bytes = self
            .blob
            .slice_with_f64_and_f64(self.offset as f64, end as f64)
            .and_then(|part| self.reader.read_as_array_buffer(&part))
            .map_err(|_| std::io::Error::other("cannot read original media"))?;
        Uint8Array::new(&bytes).copy_to(&mut out[..count as usize]);
        self.offset = end;
        Ok(count as usize)
    }
}

impl std::io::Seek for OriginalFile {
    fn seek(&mut self, position: std::io::SeekFrom) -> std::io::Result<u64> {
        use std::io::SeekFrom;
        let next = match position {
            SeekFrom::Start(next) => Some(next),
            SeekFrom::End(delta) => self.size.checked_add_signed(delta),
            SeekFrom::Current(delta) => self.offset.checked_add_signed(delta),
        };
        self.offset = next.ok_or(std::io::ErrorKind::InvalidInput)?;
        Ok(self.offset)
    }
}

#[wasm_bindgen(js_name = mediaProvenance)]
pub fn media_provenance(blob: web_sys::Blob, format: &str) -> Option<String> {
    let source = OriginalFile {
        size: blob.size() as u64,
        blob,
        reader: web_sys::FileReaderSync::new().ok()?,
        offset: 0,
    };
    crate::declared_ai(source, format).map(str::to_owned)
}
