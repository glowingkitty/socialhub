//! Streaming projection of Telegram Desktop's contacts.list. Skipped values use
//! only string/escape and nesting state, including any messages in chats.
use super::{
    fold, root, valid_phone, ImportError, Names, Private, CHUNK_SIZE, MAX_BYTES, MAX_ENTRIES,
};
use crate::projection::{normalize_phone, repaired_name};
use serde::Serialize;
use std::{collections::HashMap, io::Read};
use zeroize::{Zeroize, Zeroizing};

const INVALID: ImportError = ImportError(
    "Could not read contacts.list. Choose result.json exported with Contacts list selected.",
);
const NO_LIST: ImportError = ImportError("No Telegram contacts list found. In Telegram Desktop, select Contacts list and export as JSON.");
const SIGNAL: ImportError =
    ImportError("This is a Signal export. Choose Signal to import main.jsonl.");
pub const HTML: ImportError = ImportError("This is an HTML export. In Telegram Desktop, export again with Contacts list selected and choose JSON, then select result.json.");
const TOKEN_LIMIT: usize = 4096;

#[derive(Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Counts {
    pub contacts: usize,
    pub no_phone: usize,
    pub invalid_phone: usize,
    pub missing_name: usize,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Contact {
    pub name: String,
    pub phones: Vec<String>,
    pub telegram_links: Vec<String>,
}

impl Drop for Contact {
    fn drop(&mut self) {
        self.name.zeroize();
        self.phones.zeroize();
        self.telegram_links.zeroize();
    }
}

#[derive(Serialize)]
pub struct Import {
    pub counts: Counts,
    pub contacts: Vec<Contact>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Scope {
    Root,
    Contacts,
    List,
    Row,
}

#[derive(Clone, Copy)]
enum Field {
    Contacts,
    List,
    Given,
    Family,
    Phone,
    Ignore,
}

#[derive(Clone, Copy)]
enum Next {
    First,
    Member,
    Colon(Field),
    Value(Field),
    End,
}

struct Frame {
    scope: Scope,
    next: Next,
}

#[derive(Default)]
struct Row {
    name: Names,
    phone: Option<Private>,
    invalid_phone: bool,
}

enum Capture {
    Key,
    Field(Field),
}

struct Quoted {
    escape: bool,
    capture: Option<Capture>,
}

enum Input {
    Normal,
    Quoted(Quoted),
    Opaque {
        depth: u64,
        quoted: bool,
        escape: bool,
    },
    Scalar,
}

pub struct Parser {
    bytes: u64,
    country_code: u16,
    stack: Vec<Frame>,
    input: Input,
    token: Zeroizing<Vec<u8>>,
    overflow: bool,
    prefix: u8,
    root_started: bool,
    list_found: bool,
    telegram_key: bool,
    signal_key: bool,
    row: Row,
    people: Vec<(Names, Private)>,
    counts: Counts,
}

impl Default for Parser {
    fn default() -> Self {
        Self {
            bytes: 0,
            country_code: 0,
            stack: Vec::with_capacity(4),
            input: Input::Normal,
            token: Zeroizing::new(Vec::with_capacity(TOKEN_LIMIT)),
            overflow: false,
            prefix: 0,
            root_started: false,
            list_found: false,
            telegram_key: false,
            signal_key: false,
            row: Row::default(),
            people: Vec::new(),
            counts: Counts::default(),
        }
    }
}

impl Parser {
    /// Treat unprefixed input as national only when a calling code is supplied.
    pub fn with_country_code(mut self, country_code: u16) -> Self {
        self.country_code = country_code;
        self
    }

    pub fn push(&mut self, chunk: &[u8]) -> Result<u64, ImportError> {
        self.bytes = self.bytes.saturating_add(chunk.len() as u64);
        if self.bytes > MAX_BYTES {
            return Err(ImportError("Telegram export exceeds 512 MiB."));
        }
        for &byte in chunk {
            self.byte(byte)?;
        }
        Ok(self.bytes)
    }

    // The existing Signal reader can identify a Telegram export without reading
    // its contact rows. Stop immediately at the top-level contacts key.
    pub(super) fn probe(&mut self, chunk: &[u8]) -> Result<bool, ImportError> {
        for &byte in chunk {
            self.byte(byte)?;
            if self.telegram_key {
                return Ok(true);
            }
            if self.signal_key {
                return Err(SIGNAL);
            }
            if self.root_started && self.stack.is_empty() {
                return Err(NO_LIST);
            }
        }
        Ok(false)
    }

    fn byte(&mut self, byte: u8) -> Result<(), ImportError> {
        if !self.root_started {
            match (self.prefix, byte) {
                (0, 0xef) | (1, 0xbb) | (2, 0xbf) => {
                    self.prefix += 1;
                    return Ok(());
                }
                (1 | 2, _) => return Err(NO_LIST),
                _ => self.prefix = 4,
            }
        }
        match &mut self.input {
            Input::Quoted(quoted) => {
                let end = byte == b'"' && !quoted.escape;
                quoted.escape = byte == b'\\' && !quoted.escape;
                if quoted.capture.is_some() {
                    if self.token.len() < TOKEN_LIMIT {
                        self.token.push(byte);
                    } else {
                        self.overflow = true;
                    }
                }
                if end {
                    let Input::Quoted(quoted) = std::mem::replace(&mut self.input, Input::Normal)
                    else {
                        unreachable!()
                    };
                    if let Some(capture) = quoted.capture {
                        let result = self.project(capture);
                        self.token.as_mut_slice().zeroize();
                        self.token.clear();
                        self.overflow = false;
                        result?;
                    }
                }
                return Ok(());
            }
            Input::Opaque {
                depth,
                quoted,
                escape,
            } => {
                if *quoted {
                    if byte == b'"' && !*escape {
                        *quoted = false;
                    }
                    *escape = byte == b'\\' && !*escape;
                } else {
                    match byte {
                        b'"' => *quoted = true,
                        b'{' | b'[' => *depth += 1,
                        b'}' | b']' => *depth -= 1,
                        _ => {}
                    }
                }
                if *depth == 0 {
                    self.input = Input::Normal;
                }
                return Ok(());
            }
            Input::Scalar if !matches!(byte, b',' | b'}' | b']' | b' ' | b'\n' | b'\r' | b'\t') => {
                return Ok(())
            }
            Input::Scalar => self.input = Input::Normal,
            Input::Normal => {}
        }

        if matches!(byte, b' ' | b'\n' | b'\r' | b'\t') {
            return Ok(());
        }
        let Some(frame) = self.stack.last_mut() else {
            if self.root_started {
                return Err(self.no_list_or_invalid());
            }
            if byte == b'<' {
                return Err(HTML);
            }
            if byte != b'{' {
                return Err(NO_LIST);
            }
            self.root_started = true;
            self.open(Scope::Root);
            return Ok(());
        };

        let scope = frame.scope;
        match (frame.next, byte) {
            (Next::First | Next::End, b']') if scope == Scope::List => {
                self.stack.pop();
            }
            (Next::First | Next::End, b'}') if scope != Scope::List => {
                self.stack.pop();
                if scope == Scope::Row {
                    self.add_row()?;
                }
            }
            (Next::End, b',') => frame.next = Next::Member,
            (Next::Colon(field), b':') => frame.next = Next::Value(field),
            (Next::Value(field), _) => {
                frame.next = Next::End;
                self.value(field, byte)?;
            }
            (Next::First | Next::Member, b'{') if scope == Scope::List => {
                frame.next = Next::End;
                self.open(Scope::Row);
            }
            (Next::First | Next::Member, b'"') if scope != Scope::List => {
                self.quote(Some(Capture::Key))
            }
            _ => return Err(INVALID),
        }
        Ok(())
    }

    fn open(&mut self, scope: Scope) {
        self.stack.push(Frame {
            scope,
            next: Next::First,
        });
    }

    fn quote(&mut self, capture: Option<Capture>) {
        if capture.is_some() {
            self.token.push(b'"');
        }
        self.input = Input::Quoted(Quoted {
            escape: false,
            capture,
        });
    }

    fn value(&mut self, field: Field, byte: u8) -> Result<(), ImportError> {
        match (field, byte) {
            (Field::Contacts, b'{') => self.open(Scope::Contacts),
            (Field::List, b'[') if !self.list_found => {
                self.list_found = true;
                self.open(Scope::List);
            }
            (Field::Contacts | Field::List, _) => return Err(INVALID),
            (Field::Given | Field::Family | Field::Phone, b'"') => {
                self.quote(Some(Capture::Field(field)))
            }
            (_, byte) => {
                if matches!(field, Field::Phone) {
                    self.row.invalid_phone = true;
                }
                match byte {
                    b'"' => self.quote(None),
                    b'{' | b'[' => {
                        self.input = Input::Opaque {
                            depth: 1,
                            quoted: false,
                            escape: false,
                        }
                    }
                    b'-' | b'0'..=b'9' | b't' | b'f' | b'n' => self.input = Input::Scalar,
                    _ => return Err(INVALID),
                }
            }
        }
        Ok(())
    }

    fn project(&mut self, capture: Capture) -> Result<(), ImportError> {
        let decoded = (!self.overflow)
            .then(|| serde_json::from_slice::<String>(&self.token).ok())
            .flatten()
            .map(Private::new);
        match capture {
            Capture::Key => {
                let frame = self.stack.last_mut().expect("key has a frame");
                let key = decoded.as_ref().map_or("", |key| key.as_str());
                let field = match (frame.scope, key) {
                    (Scope::Root, "recipient" | "chat" | "chatItem" | "backupInfo") => {
                        self.signal_key = true;
                        Field::Ignore
                    }
                    (Scope::Root, "contacts") => {
                        if self.telegram_key {
                            return Err(INVALID);
                        }
                        self.telegram_key = true;
                        Field::Contacts
                    }
                    (Scope::Contacts, "list") => Field::List,
                    (Scope::Row, "first_name") => Field::Given,
                    (Scope::Row, "last_name") => Field::Family,
                    (Scope::Row, "phone_number") => Field::Phone,
                    _ => Field::Ignore,
                };
                frame.next = Next::Colon(field);
            }
            Capture::Field(Field::Phone) => {
                self.row.invalid_phone = decoded.is_none();
                self.row.phone = decoded
                    .as_ref()
                    .and_then(|value| normalize_phone(value, self.country_code));
            }
            Capture::Field(field) => {
                let name = decoded.or_else(|| {
                    (!self.overflow)
                        .then(|| repaired_name(&self.token))
                        .flatten()
                        .map(Private::new)
                });
                let clean = name.map_or_else(Private::default, |name| {
                    Private::new(name.split_whitespace().collect::<Vec<_>>().join(" "))
                });
                match field {
                    Field::Given => self.row.name.given = clean,
                    Field::Family => self.row.name.family = clean,
                    _ => unreachable!(),
                }
            }
        }
        Ok(())
    }

    fn add_row(&mut self) -> Result<(), ImportError> {
        let Row {
            name,
            phone,
            invalid_phone,
        } = std::mem::take(&mut self.row);
        match phone {
            _ if invalid_phone => self.counts.invalid_phone += 1,
            None => self.counts.no_phone += 1,
            Some(phone) if !valid_phone(&phone) => self.counts.invalid_phone += 1,
            Some(_) if !name.present() => self.counts.missing_name += 1,
            Some(phone) => self.people.push((name, phone)),
        }
        if self.people.len() > MAX_ENTRIES {
            return Err(ImportError("Telegram export contains too many contacts."));
        }
        Ok(())
    }

    fn no_list_or_invalid(&self) -> ImportError {
        if self.list_found {
            INVALID
        } else if self.signal_key && !self.telegram_key {
            SIGNAL
        } else {
            NO_LIST
        }
    }

    pub fn finish(mut self) -> Result<Import, ImportError> {
        if !self.list_found {
            return Err(self.no_list_or_invalid());
        }
        if !self.stack.is_empty() || !matches!(self.input, Input::Normal) {
            return Err(INVALID);
        }

        // Union by phone and complete name before choosing the first name in file order.
        let mut parents: Vec<_> = (0..self.people.len()).collect();
        let mut phones = HashMap::new();
        let mut names = HashMap::new();
        for (i, (name, phone)) in self.people.iter().enumerate() {
            let by_phone = phones.insert(phone, i);
            let by_name = name.key().and_then(|key| names.insert(key, i));
            for previous in [by_phone, by_name].into_iter().flatten() {
                let earlier = root(&mut parents, previous);
                let current = root(&mut parents, i);
                parents[current] = earlier;
            }
        }
        drop(phones);
        drop(names);

        let mut groups = HashMap::<_, Contact>::new();
        for (i, (name, phone)) in self.people.into_iter().enumerate() {
            let contact = groups
                .entry(root(&mut parents, i))
                .or_insert_with(|| Contact {
                    name: name.display(),
                    phones: Vec::new(),
                    telegram_links: Vec::new(),
                });
            contact.phones.push(phone.to_string());
        }
        let mut sorted: Vec<_> = groups
            .into_values()
            .map(|mut contact| {
                contact.phones.sort_unstable();
                contact.phones.dedup();
                contact.telegram_links = contact
                    .phones
                    .iter()
                    .map(|phone| format!("https://t.me/{phone}"))
                    .collect();
                (fold(&contact.name), contact)
            })
            .collect();
        sorted.sort_by(|(a_name, a), (b_name, b)| {
            a_name
                .as_str()
                .cmp(b_name.as_str())
                .then_with(|| a.phones[0].cmp(&b.phones[0]))
        });
        self.counts.contacts = sorted.len();
        Ok(Import {
            counts: self.counts,
            contacts: sorted.into_iter().map(|(_, contact)| contact).collect(),
        })
    }
}

pub fn read(source: impl Read, progress: impl FnMut(u64)) -> Result<Import, ImportError> {
    read_with_country_code(source, 0, progress)
}

pub fn read_with_country_code(
    mut source: impl Read,
    country_code: u16,
    mut progress: impl FnMut(u64),
) -> Result<Import, ImportError> {
    let mut buffer = Zeroizing::new(vec![0; CHUNK_SIZE]);
    let mut parser = Parser::default().with_country_code(country_code);
    loop {
        let n = match source.read(&mut buffer) {
            Ok(0) => break,
            Ok(n) => n,
            Err(error) if error.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => return Err(ImportError("Could not read the Telegram export.")),
        };
        let parsed = parser.push(&buffer[..n]);
        buffer[..n].zeroize();
        progress(parsed?);
    }
    parser.finish()
}
