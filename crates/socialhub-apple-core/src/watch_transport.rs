//! URLSession supplies HTTPS for the shared Rust client on watchOS.
use anyhow::{ensure, Context, Result};
use socialhub_client_core::{Request, Response, Transport};
use std::ffi::{c_char, c_void, CString};

const LIMIT: usize = 16 * 1024 * 1024;
type Complete = unsafe extern "C" fn(*mut c_void, u16, bool, *const u8, usize);
pub(crate) type Network = unsafe extern "C" fn(
    *const c_char,
    *const c_char,
    *const c_char,
    *const u8,
    usize,
    *mut c_void,
    Complete,
);

#[derive(Clone)]
pub(crate) struct WatchTransport {
    pub base: String,
    pub request: Network,
}

unsafe extern "C" fn complete(
    context: *mut c_void,
    status: u16,
    json: bool,
    bytes: *const u8,
    count: usize,
) {
    let response = &mut *context.cast::<Result<Response>>();
    if status == 0 || count > LIMIT || (count > 0 && bytes.is_null()) {
        return;
    }
    let body = if count == 0 {
        vec![]
    } else {
        std::slice::from_raw_parts(bytes, count).to_vec()
    };
    *response = (|| {
        let json = if json && !body.is_empty() {
            Some(serde_json::from_slice(&body)?)
        } else {
            None
        };
        Ok(Response { status, json, body })
    })();
}

impl Transport for WatchTransport {
    fn request(&mut self, r: Request) -> Result<Response> {
        ensure!(
            r.path.starts_with('/') && !r.path.starts_with("//") && !r.path.contains('#'),
            "invalid_request_path"
        );
        let mut url = url::Url::parse(&format!("{}{}", self.base, r.path))?;
        if !r.query.is_empty() {
            url.query_pairs_mut().extend_pairs(&r.query);
        }
        let url = CString::new(url.as_str())?;
        let method = CString::new(r.method)?;
        let mut headers = r.headers;
        let body = match r.json {
            Some(value) => {
                headers.insert("Content-Type".into(), "application/json".into());
                Some(serde_json::to_vec(&value)?)
            }
            None => r.body,
        };
        let headers = CString::new(serde_json::to_vec(&headers)?)?;
        let mut out: Result<Response> = Err(anyhow::anyhow!("transport_failed"));
        // The adapter waits on the Rust worker queue and calls complete synchronously.
        // All pointers are borrowed and stay alive until it returns.
        unsafe {
            (self.request)(
                method.as_ptr(),
                url.as_ptr(),
                headers.as_ptr(),
                body.as_ref()
                    .map_or(std::ptr::null(), |value| value.as_ptr()),
                body.as_ref().map_or(0, Vec::len),
                (&mut out as *mut Result<Response>).cast(),
                complete,
            );
        }
        out.context("watch_network")
    }
}
