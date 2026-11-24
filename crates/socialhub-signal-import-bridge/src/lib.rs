//! Import-only ABI for Swift and WebAssembly. It has no transport or storage API.
//! For each call, a non-null handle must come from contact_import_new or either legacy constructor, be exclusively
//! owned by the caller, and remain live until signal_free is called exactly once.

use socialhub_signal_import::{telegram, ImportError, Parser, CHUNK_SIZE};
use zeroize::{Zeroize, Zeroizing};

enum Source {
    Signal(Box<Parser>),
    Telegram(Box<telegram::Parser>),
}

impl Source {
    fn push(&mut self, input: &[u8]) -> Result<u64, ImportError> {
        match self {
            Self::Signal(parser) => parser.push(input),
            Self::Telegram(parser) => parser.push(input),
        }
    }
}

pub struct Session {
    parser: Option<Source>,
    chunk: Zeroizing<Vec<u8>>,
    result: Zeroizing<Vec<u8>>,
}

#[no_mangle]
pub extern "C" fn signal_new() -> *mut Session {
    new_session(Source::Signal(Box::default()))
}

#[no_mangle]
pub extern "C" fn telegram_new() -> *mut Session {
    new_session(Source::Telegram(Box::default()))
}

#[no_mangle]
pub extern "C" fn contact_import_new(telegram: u8, country_code: u16) -> *mut Session {
    let parser = if telegram != 0 {
        Source::Telegram(Box::new(
            telegram::Parser::default().with_country_code(country_code),
        ))
    } else {
        Source::Signal(Box::new(Parser::default().with_country_code(country_code)))
    };
    new_session(parser)
}

fn new_session(parser: Source) -> *mut Session {
    Box::into_raw(Box::new(Session {
        parser: Some(parser),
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
    let encoded = match parser {
        Source::Signal(parser) => parser
            .finish()
            .map(|import| serde_json::to_writer(&mut *session.result, &import)),
        Source::Telegram(parser) => parser
            .finish()
            .map(|import| serde_json::to_writer(&mut *session.result, &import)),
    };
    match encoded {
        Ok(result) => i32::from(result.is_err()),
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
/// This consumes the exclusively owned handle returned by an import constructor.
#[no_mangle]
pub unsafe extern "C" fn signal_free(session: *mut Session) {
    drop(unsafe { Box::from_raw(session) });
}
