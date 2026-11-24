//! Offline Signal export projection. No line, message, or general JSON value is buffered.
mod projection;
pub mod telegram;

use projection::{Line, Record};
use serde::Serialize;
use std::{collections::HashMap, fmt, io::Read};
use unicode_casefold::UnicodeCaseFold;
use zeroize::{Zeroize, Zeroizing};

pub const CHUNK_SIZE: usize = 64 * 1024;
pub const MAX_BYTES: u64 = 512 * 1024 * 1024;
const MAX_ENTRIES: usize = 100_000;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ImportError(&'static str);
impl fmt::Display for ImportError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.0)
    }
}
impl std::error::Error for ImportError {}

#[derive(Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Counts {
    recipients: usize,
    ignored_recipients: usize,
    skipped_lines: usize,
    missing_name_or_phone: usize,
    without_direct_chat: usize,
    contacts: usize,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Contact {
    pub name: String,
    pub phones: Vec<String>,
    pub signal_links: Vec<String>,
    pub last_contact: Option<u64>,
}

impl Drop for Contact {
    fn drop(&mut self) {
        self.name.zeroize();
        self.phones.zeroize();
        self.signal_links.zeroize();
    }
}

#[derive(Serialize)]
pub struct Import {
    pub counts: Counts,
    pub contacts: Vec<Contact>,
}

#[derive(Clone, Default, Eq, PartialEq)]
struct Private(Zeroizing<String>);

impl Private {
    fn new(value: String) -> Self {
        Self(Zeroizing::new(value))
    }
}

impl std::hash::Hash for Private {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        self.0.as_str().hash(state);
    }
}

impl std::ops::Deref for Private {
    type Target = String;
    fn deref(&self) -> &String {
        &self.0
    }
}

impl std::ops::DerefMut for Private {
    fn deref_mut(&mut self) -> &mut String {
        &mut self.0
    }
}
type Id = Private;

#[derive(Default)]
struct Names {
    given: Private,
    family: Private,
}

impl Names {
    fn present(&self) -> bool {
        !self.given.is_empty() || !self.family.is_empty()
    }

    fn key(&self) -> Option<(Private, Private)> {
        if self.given.is_empty() || self.family.is_empty() {
            return None;
        }
        Some((fold(&self.given), fold(&self.family)))
    }

    fn display(&self) -> String {
        match (self.given.is_empty(), self.family.is_empty()) {
            (true, _) => self.family.to_string(),
            (_, true) => self.given.to_string(),
            _ => format!("{} {}", self.given.as_str(), self.family.as_str()),
        }
    }
}

fn fold(s: &str) -> Private {
    Private::new(s.case_fold().collect())
}

#[derive(Default)]
struct Person {
    id: Id,
    phone: Option<Private>,
    aci: Private,
    pni: Private,
    registered: bool,
    system: Names,
    profile: Names,
}

#[derive(Default)]
struct Chat {
    recipient: Option<Id>,
    last: Option<u64>,
}

#[derive(Default)]
pub struct Parser {
    bytes: u64,
    line: Line,
    source_probe: Option<Box<telegram::Parser>>,
    people: Vec<Person>,
    chats: HashMap<Id, Chat>,
    counts: Counts,
    saw_export_record: bool,
}

impl Parser {
    /// Treat unprefixed input as national only when a calling code is supplied.
    pub fn with_country_code(mut self, country_code: u16) -> Self {
        self.line.country_code = country_code;
        self
    }

    pub fn push(&mut self, mut chunk: &[u8]) -> Result<u64, ImportError> {
        if self.bytes == 0 && self.source_probe.is_none() {
            self.source_probe = Some(Box::default());
        }
        if let Some(probe) = &mut self.source_probe {
            match probe.probe(chunk) {
                Ok(true) => {
                    return Err(ImportError(
                        "This is a Telegram export. Choose Telegram to import result.json.",
                    ))
                }
                Err(error) if error == telegram::HTML => return Err(error),
                Err(_) => self.source_probe = None,
                Ok(false) => {}
            }
        }
        self.bytes = self.bytes.saturating_add(chunk.len() as u64);
        if self.bytes > MAX_BYTES {
            return Err(ImportError("Signal export exceeds 512 MiB."));
        }
        while let Some(end) = memchr::memchr(b'\n', chunk) {
            self.line.push(&chunk[..end]);
            self.end_line()?;
            chunk = &chunk[end + 1..];
        }
        self.line.push(chunk);
        Ok(self.bytes)
    }

    fn end_line(&mut self) -> Result<(), ImportError> {
        match self.line.take() {
            Record::Person(person) => {
                self.saw_export_record = true;
                self.counts.recipients += 1;
                self.people.push(person);
            }
            Record::IgnoredRecipient => {
                self.saw_export_record = true;
                self.counts.recipients += 1;
                self.counts.ignored_recipients += 1;
            }
            Record::Chat(id, recipient) => {
                self.saw_export_record = true;
                self.chats.entry(id).or_default().recipient = Some(recipient);
            }
            Record::Message(id, date) => {
                let chat = self.chats.entry(id).or_default();
                chat.last = chat.last.max(Some(date));
            }
            Record::Malformed => self.counts.skipped_lines += 1,
            Record::Ignored => {}
        }
        if self.people.len() > MAX_ENTRIES || self.chats.len() > MAX_ENTRIES {
            return Err(ImportError(
                "Signal export contains too many recipients or chats.",
            ));
        }
        Ok(())
    }

    pub fn finish(mut self) -> Result<Import, ImportError> {
        self.end_line()?;
        if !self.saw_export_record {
            return Err(ImportError(
                "Choose a Signal export containing recipient or chat records.",
            ));
        }

        let mut recent = HashMap::<Id, Option<u64>>::new();
        for chat in self.chats.into_values() {
            if let Some(id) = chat.recipient {
                let last = recent.entry(id).or_default();
                *last = (*last).max(chat.last);
            }
        }

        let mut parents: Vec<_> = (0..self.people.len()).collect();
        let mut identifiers = HashMap::new();
        for (i, person) in self.people.iter().enumerate() {
            let phone = person.phone.as_ref().map_or("", |value| value.as_str());
            for (kind, identity) in [phone, person.aci.as_str(), person.pni.as_str()]
                .into_iter()
                .enumerate()
            {
                if identity.is_empty() {
                    continue;
                }
                if let Some(previous) = identifiers.insert((kind, identity), i) {
                    let earlier = root(&mut parents, previous);
                    let current = root(&mut parents, i);
                    parents[current] = earlier;
                }
            }
        }
        drop(identifiers);

        #[derive(Default)]
        struct Merged {
            system: Names,
            profile: Names,
            phone: Option<Private>,
            registered_phone: Option<Private>,
            direct: bool,
            last: Option<u64>,
        }
        let mut groups = Vec::new();
        groups.resize_with(self.people.len(), || None::<Merged>);
        let mut order = Vec::new();
        for (i, person) in self.people.into_iter().enumerate() {
            let index = root(&mut parents, i);
            let merged = groups[index].get_or_insert_with(|| {
                order.push(index);
                Merged::default()
            });
            if !merged.system.present() && person.system.present() {
                merged.system = person.system;
            }
            if !merged.profile.present() && person.profile.present() {
                merged.profile = person.profile;
            }
            if let Some(phone) = person.phone {
                if person.registered && merged.registered_phone.is_none() {
                    merged.registered_phone = Some(phone.clone());
                }
                if merged.phone.is_none() {
                    merged.phone = Some(phone);
                }
            }
            if let Some(last) = recent.get(&person.id) {
                merged.direct = true;
                merged.last = merged.last.max(*last);
            }
        }

        let mut contacts = Vec::<Contact>::new();
        let mut names = HashMap::new();
        for index in order {
            let merged = groups[index].take().expect("group was populated");
            let name = if merged.system.present() {
                merged.system
            } else {
                merged.profile
            };
            let Some(phone) = merged
                .registered_phone
                .or(merged.phone)
                .filter(|p| valid_phone(p))
            else {
                self.counts.missing_name_or_phone += 1;
                continue;
            };
            if !name.present() {
                self.counts.missing_name_or_phone += 1;
                continue;
            }
            if !merged.direct {
                self.counts.without_direct_chat += 1;
                continue;
            }
            let existing = name
                .key()
                .map(|key| *names.entry(key).or_insert(contacts.len()));
            if let Some(contact) = existing.and_then(|i| contacts.get_mut(i)) {
                add_number(contact, &phone);
                contact.last_contact = contact.last_contact.max(merged.last);
            } else {
                let mut contact = Contact {
                    name: name.display(),
                    phones: Vec::new(),
                    signal_links: Vec::new(),
                    last_contact: merged.last,
                };
                add_number(&mut contact, &phone);
                contacts.push(contact);
            }
        }
        let mut sorted: Vec<_> = contacts.into_iter().map(|c| (fold(&c.name), c)).collect();
        sorted.sort_by(|(a_name, a), (b_name, b)| {
            b.last_contact
                .cmp(&a.last_contact)
                .then_with(|| a_name.as_str().cmp(b_name.as_str()))
                .then_with(|| a.phones[0].cmp(&b.phones[0]))
        });
        self.counts.contacts = sorted.len();
        Ok(Import {
            counts: self.counts,
            contacts: sorted.into_iter().map(|(_, c)| c).collect(),
        })
    }
}

fn root(parents: &mut [usize], mut x: usize) -> usize {
    while parents[x] != x {
        parents[x] = parents[parents[x]];
        x = parents[x];
    }
    x
}

fn add_number(contact: &mut Contact, phone: &str) {
    contact.phones.push(phone.to_owned());
    contact
        .signal_links
        .push(format!("https://signal.me/#p/{phone}"));
}

fn valid_phone(phone: &str) -> bool {
    let digits = phone.strip_prefix('+').unwrap_or_default().as_bytes();
    (7..=15).contains(&digits.len()) && digits[0] != b'0' && digits.iter().all(u8::is_ascii_digit)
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
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => return Err(ImportError("Could not read the Signal export.")),
        };
        let parsed = parser.push(&buffer[..n]);
        buffer[..n].zeroize();
        progress(parsed?);
    }
    parser.finish()
}
