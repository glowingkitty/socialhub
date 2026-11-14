//! Narrow C ABI used to prove Swift can call the exact shared Rust crypto core.
//! This is a test bridge, not a reviewed production Apple secret-storage layer.

use std::ffi::{c_char, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};

const MAX_INPUT: usize = 8 * 1024 * 1024;

/// Returns an owned NUL-terminated JSON string for success or a JSON error.
///
/// # Safety
/// `input` must reference `input_len` initialized bytes and `output` must be a
/// writable pointer. The caller must free the returned pointer exactly once.
#[no_mangle]
pub unsafe extern "C" fn socialhub_spike_dispatch(
    input: *const u8,
    input_len: usize,
    output: *mut *mut c_char,
) -> i32 {
    if output.is_null() {
        return 1;
    }
    // SAFETY: The caller promised a writable output pointer.
    unsafe { *output = std::ptr::null_mut() };
    if input.is_null() || input_len > MAX_INPUT {
        return 2;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: The caller promised `input_len` readable bytes.
        let bytes = unsafe { std::slice::from_raw_parts(input, input_len) };
        let text = std::str::from_utf8(bytes).map_err(|_| 3)?;
        let answer = socialhub_crypto::dispatch(text).map_err(|_| 4)?;
        CString::new(answer).map_err(|_| 4)
    }));
    match result {
        Ok(Ok(answer)) => {
            // SAFETY: The caller promised a writable output pointer.
            unsafe { *output = answer.into_raw() };
            0
        }
        Ok(Err(code)) => code,
        Err(_) => 5,
    }
}

/// # Safety
/// `output` must be a pointer returned by `socialhub_spike_dispatch`, used once.
#[no_mangle]
pub unsafe extern "C" fn socialhub_spike_free(output: *mut c_char) {
    if !output.is_null() {
        // SAFETY: The caller promised this came from CString::into_raw once.
        drop(unsafe { CString::from_raw(output) });
    }
}
