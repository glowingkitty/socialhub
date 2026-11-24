//! Import-only ABI for Swift and WebAssembly. It has no transport or storage API.
//! For each call, a non-null handle must come from signal_new, be exclusively
//! owned by the caller, and remain live until signal_free is called exactly once.

use socialhub_signal_import::{Parser, CHUNK_SIZE};
use zeroize::{Zeroize, Zeroizing};

pub struct Session {
    parser: Option<Parser>,
    chunk: Zeroizing<Vec<u8>>,
    result: Zeroizing<Vec<u8>>,
}

#[no_mangle]
pub extern "C" fn signal_new() -> *mut Session {
    Box::into_raw(Box::new(Session {
        parser: Some(Parser::default()),
        chunk: Zeroizing::new(vec![0; CHUNK_SIZE]),
        result: Zeroizing::new(Vec::new()),
    }))
}

#[no_mangle]
pub extern "C" fn signal_chunk_size() -> usize {
    CHUNK_SIZE
}

/// # Safety
/// The caller may fill at most signal_chunk_size bytes before calling signal_push.
#[no_mangle]
pub unsafe extern "C" fn signal_chunk(session: &mut Session) -> *mut u8 {
    session.chunk.as_mut_ptr()
}

/// # Safety
/// The caller must complete all writes to the chunk before calling this.
#[no_mangle]
pub unsafe extern "C" fn signal_push(session: &mut Session, len: usize) -> i32 {
    if len > CHUNK_SIZE {
        session.chunk.as_mut_slice().zeroize();
        return 1;
    }
    let input = &mut session.chunk[..len];
    let result = session.parser.as_mut().map(|parser| parser.push(input));
    input.zeroize();
    match result {
        Some(Ok(_)) => 0,
        Some(Err(error)) => {
            session.parser = None;
            session
                .result
                .extend_from_slice(error.to_string().as_bytes());
            1
        }
        None => 1,
    }
}

/// # Safety
/// The caller must stop writing to the chunk and call this at most once.
#[no_mangle]
pub unsafe extern "C" fn signal_finish(session: &mut Session) -> i32 {
    let Some(parser) = session.parser.take() else {
        return 1;
    };
    match parser.finish() {
        Ok(import) => i32::from(serde_json::to_writer(&mut *session.result, &import).is_err()),
        Err(error) => {
            session
                .result
                .extend_from_slice(error.to_string().as_bytes());
            1
        }
    }
}

/// # Safety
/// The returned bytes are read-only, valid until the next call that modifies the session.
#[no_mangle]
pub unsafe extern "C" fn signal_result(session: &Session) -> *const u8 {
    session.result.as_ptr()
}

/// # Safety
/// The session must be live and no mutable alias may exist.
#[no_mangle]
pub unsafe extern "C" fn signal_result_size(session: &Session) -> usize {
    session.result.len()
}

/// # Safety
/// This consumes the exclusively owned handle returned by signal_new.
#[no_mangle]
pub unsafe extern "C" fn signal_free(session: *mut Session) {
    drop(unsafe { Box::from_raw(session) });
}
