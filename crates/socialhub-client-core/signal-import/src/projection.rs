use super::{Id, Person, Private};
use serde::de::{Deserializer, Visitor};
use std::fmt;
use zeroize::{Zeroize, Zeroizing};

pub(super) enum Record {
    Person(Person),
    IgnoredRecipient,
    Chat(Id, Id),
    Message(Id, u64),
    Malformed,
    Ignored,
}

#[derive(Clone, Copy, Default, PartialEq, Eq)]
enum Key {
    #[default]
    Other,
    Recipient,
    Chat,
    ChatItem,
    Contact,
    IgnoredRecipient,
    Id,
    RecipientId,
    ChatId,
    DateSent,
    Real,
    Directionless,
    Phone,
    Aci,
    Pni,
    Registered,
    SystemGiven,
    SystemFamily,
    ProfileGiven,
    ProfileFamily,
}

impl Key {
    fn member(scope: Self, name: &str) -> Self {
        use Key::*;
        match (scope, name) {
            (Other, "recipient") => Recipient,
            (Other, "chat") => Chat,
            (Other, "chatItem") => ChatItem,
            (Recipient, "contact") => Contact,
            (Recipient, "group" | "self" | "releaseNotes" | "distributionList") => IgnoredRecipient,
            (Recipient | Chat, "id") => Id,
            (Chat, "recipientId") => RecipientId,
            (ChatItem, "chatId") => ChatId,
            (ChatItem, "dateSent") => DateSent,
            (ChatItem, "incoming" | "outgoing") => Real,
            (ChatItem, "directionless") => Directionless,
            (Contact, "e164") => Phone,
            (Contact, "aci") => Aci,
            (Contact, "pni") => Pni,
            (Contact, "registered") => Registered,
            (Contact, "systemGivenName") => SystemGiven,
            (Contact, "systemFamilyName") => SystemFamily,
            (Contact, "profileGivenName") => ProfileGiven,
            (Contact, "profileFamilyName") => ProfileFamily,
            _ => Other,
        }
    }

    fn name(self) -> bool {
        matches!(
            self,
            Self::SystemGiven | Self::SystemFamily | Self::ProfileGiven | Self::ProfileFamily
        )
    }

    fn scalar(self) -> bool {
        matches!(
            self,
            Self::Id
                | Self::RecipientId
                | Self::ChatId
                | Self::DateSent
                | Self::Registered
                | Self::Phone
                | Self::Aci
                | Self::Pni
                | Self::SystemGiven
                | Self::SystemFamily
                | Self::ProfileGiven
                | Self::ProfileFamily
        )
    }
}

#[derive(Clone, Copy, Default, PartialEq, Eq)]
enum Position {
    #[default]
    Key,
    Colon,
    Value,
    End,
}

#[derive(Clone, Copy, Default)]
struct Object {
    scope: Key,
    member: Key,
    next: Position,
}

struct Token {
    quoted: bool,
    escape: bool,
    capture: bool,
    is_key: bool,
}

const SCALAR_SIZE: usize = 512;
const NAME_SIZE: usize = 4096;

pub(super) struct Line {
    depth: usize,
    pub(super) country_code: u16,
    objects: [Object; 3],
    token: Option<Token>,
    scratch: Zeroizing<Vec<u8>>,
    len: usize,
    overflow: bool,
    envelope: Key,
    contact: bool,
    ignored: bool,
    real: bool,
    directionless: bool,
    skip: bool,
    invalid: bool,
    started: bool,
    person: Person,
    id: Id,
    recipient: Id,
    date: Option<u64>,
}

impl Default for Line {
    fn default() -> Self {
        Self::with_scratch(Zeroizing::new(vec![0; NAME_SIZE]))
    }
}

impl Line {
    fn with_scratch(scratch: Zeroizing<Vec<u8>>) -> Self {
        Self {
            depth: 0,
            country_code: 0,
            objects: [Object::default(); 3],
            token: None,
            scratch,
            len: 0,
            overflow: false,
            envelope: Key::Other,
            contact: false,
            ignored: false,
            real: false,
            directionless: false,
            skip: false,
            invalid: false,
            started: false,
            person: Person::default(),
            id: Id::default(),
            recipient: Id::default(),
            date: None,
        }
    }

    pub(super) fn push(&mut self, input: &[u8]) {
        for &b in input {
            if self.skip || self.invalid {
                return;
            }
            if let Some(mut token) = self.token.take() {
                if token.quoted {
                    if b == b'"' && !token.escape {
                        self.capture(&token, b);
                        self.end_token(token);
                    } else {
                        token.escape = b == b'\\' && !token.escape;
                        self.capture(&token, b);
                        self.token = Some(token);
                    }
                    continue;
                }
                if !matches!(b, b' ' | b'\t' | b'\r' | b',' | b'}' | b']') {
                    self.capture(&token, b);
                    self.token = Some(token);
                    continue;
                }
                self.end_token(token);
            }
            if matches!(b, b' ' | b'\t' | b'\r') {
                continue;
            }
            if self.depth == 0 {
                if b == b'{' && !self.started {
                    self.started = true;
                    self.depth = 1;
                } else {
                    self.invalid = true;
                }
                continue;
            }
            // For an unprojected object or array, only delimiters and escapes matter.
            if self.depth > self.objects.len()
                || self.objects[self.depth - 1].scope == Key::IgnoredRecipient
            {
                match b {
                    b'{' | b'[' => self.depth += 1,
                    b'}' | b']' => self.depth -= 1,
                    b'"' => self.start_token(b, false, false),
                    _ => {}
                }
                continue;
            }
            let object = self.objects[self.depth - 1];
            match (object.next, b) {
                (Position::Key, b'"') => self.start_token(b, true, true),
                (Position::Colon, b':') => self.objects[self.depth - 1].next = Position::Value,
                (Position::End, b',') => self.objects[self.depth - 1].next = Position::Key,
                (Position::Key | Position::End, b'}') => self.depth -= 1,
                (Position::Value, b'{' | b'[') => self.nested(object, b),
                (Position::Value, _)
                    if b == b'"' || matches!(b, b'-' | b'0'..=b'9' | b't' | b'f' | b'n') =>
                {
                    self.start_token(b, object.member.scalar(), false);
                }
                _ => self.invalid = true,
            }
        }
    }

    fn nested(&mut self, object: Object, b: u8) {
        if object.scope == Key::ChatItem {
            // Direction is identified by its member name, including when its value is
            // the first object. Nothing after this delimiter is tokenized.
            self.skip = true;
            return;
        }
        self.objects[self.depth - 1].next = Position::End;
        let scope = match (self.depth, b, object.member) {
            (1, b'{', key @ (Key::Recipient | Key::Chat | Key::ChatItem))
                if self.envelope == Key::Other =>
            {
                self.envelope = key;
                key
            }
            (2, b'{', Key::Contact) if object.scope == Key::Recipient => {
                self.contact = true;
                Key::Contact
            }
            _ => Key::IgnoredRecipient,
        };
        if object.member == Key::Registered && b == b'{' {
            self.person.registered = true;
        }
        self.depth += 1;
        if self.depth <= self.objects.len() {
            self.objects[self.depth - 1] = Object {
                scope,
                ..Object::default()
            };
        }
    }

    fn start_token(&mut self, b: u8, capture: bool, is_key: bool) {
        let token = Token {
            quoted: b == b'"',
            escape: false,
            capture,
            is_key,
        };
        self.capture(&token, b);
        self.token = Some(token);
    }

    fn capture(&mut self, token: &Token, b: u8) {
        if token.capture {
            let limit = if !token.is_key && self.objects[self.depth - 1].member.name() {
                NAME_SIZE
            } else {
                SCALAR_SIZE
            };
            if self.len == limit {
                self.overflow = true;
            } else {
                self.scratch[self.len] = b;
                self.len += 1;
            }
        }
    }

    fn end_token(&mut self, token: Token) {
        if self.depth > self.objects.len()
            || self.objects[self.depth - 1].scope == Key::IgnoredRecipient
        {
            return;
        }
        let object = &mut self.objects[self.depth - 1];
        let data = &self.scratch[..self.len];
        if token.is_key {
            let mut key = Private::default();
            if !self.overflow {
                if let Ok(value) = serde_json::from_slice::<String>(data) {
                    key = Private::new(value);
                } else {
                    self.invalid = true;
                }
            }
            let member = Key::member(object.scope, &key);
            object.member = member;
            object.next = Position::Colon;
            self.ignored |= member == Key::IgnoredRecipient;
            self.real |= member == Key::Real;
            self.directionless |= member == Key::Directionless;
        } else {
            object.next = Position::End;
            if token.capture && !self.overflow {
                let scalar = if token.quoted {
                    serde_json::from_slice::<String>(data)
                        .ok()
                        .or_else(|| object.member.name().then(|| repaired_name(data)).flatten())
                } else {
                    std::str::from_utf8(data).ok().map(str::to_owned)
                };
                if let Some(value) = scalar.map(Private::new) {
                    let id = || {
                        if token.quoted || value.parse::<u64>().is_ok() {
                            value.clone()
                        } else {
                            Id::default()
                        }
                    };
                    let name = || {
                        if token.quoted {
                            Private::new(value.split_whitespace().collect::<Vec<_>>().join(" "))
                        } else {
                            Private::default()
                        }
                    };
                    match object.member {
                        Key::Id if object.scope == Key::Recipient => self.person.id = id(),
                        Key::Id | Key::ChatId => self.id = id(),
                        Key::RecipientId => self.recipient = id(),
                        Key::DateSent => {
                            self.date = value
                                .parse()
                                .ok()
                                .filter(|date| *date <= 253_402_300_799_999)
                        }
                        Key::Phone if token.quoted || value.bytes().all(|b| b.is_ascii_digit()) => {
                            self.person.phone = normalize_phone(&value, self.country_code);
                        }
                        Key::Aci if token.quoted => {
                            self.person.aci = Private::new(value.to_ascii_lowercase())
                        }
                        Key::Pni if token.quoted => {
                            self.person.pni = Private::new(value.to_ascii_lowercase())
                        }
                        Key::Registered => {
                            self.person.registered = !token.quoted && value.as_str() == "true"
                        }
                        Key::SystemGiven => self.person.system.given = name(),
                        Key::SystemFamily => self.person.system.family = name(),
                        Key::ProfileGiven => self.person.profile.given = name(),
                        Key::ProfileFamily => self.person.profile.family = name(),
                        _ => {}
                    }
                }
            }
        }
        self.scratch[..self.len].zeroize();
        self.len = 0;
        self.overflow = false;
    }

    pub(super) fn take(&mut self) -> Record {
        // Take only the projected values. Keep the scratch allocation and clear its used bytes.
        self.scratch[..self.len].zeroize();
        let record = if self.invalid || !self.skip && self.depth != 0 {
            Record::Malformed
        } else {
            match self.envelope {
                Key::Recipient if self.contact && !self.ignored => {
                    Record::Person(std::mem::take(&mut self.person))
                }
                Key::Recipient => Record::IgnoredRecipient,
                Key::Chat if !self.id.is_empty() && !self.recipient.is_empty() => Record::Chat(
                    std::mem::take(&mut self.id),
                    std::mem::take(&mut self.recipient),
                ),
                Key::Chat => Record::Malformed,
                Key::ChatItem if self.real && !self.directionless && !self.id.is_empty() => {
                    match self.date {
                        Some(date) => Record::Message(std::mem::take(&mut self.id), date),
                        None => Record::Ignored,
                    }
                }
                _ => Record::Ignored,
            }
        };
        let country_code = self.country_code;
        *self = Self::with_scratch(std::mem::take(&mut self.scratch));
        self.country_code = country_code;
        record
    }
}

// serde_json's bytes visitor preserves unpaired UTF-16 escapes as WTF-8. Replace each
// surrogate with one U+FFFD, after serde has already decoded any valid pairs.
pub(super) fn repaired_name(data: &[u8]) -> Option<String> {
    struct Name;
    impl<'de> Visitor<'de> for Name {
        type Value = String;

        fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("a JSON name")
        }

        fn visit_bytes<E: serde::de::Error>(self, value: &[u8]) -> Result<String, E> {
            let mut clean = Zeroizing::new(value.to_vec());
            let mut index = 0;
            while let Some(window) = clean.get(index..index + 3) {
                if matches!(window, [0xed, 0xa0..=0xbf, 0x80..=0xbf]) {
                    clean[index..index + 3].copy_from_slice("�".as_bytes());
                    index += 3;
                } else {
                    index += 1;
                }
            }
            Ok(String::from_utf8_lossy(&clean).into_owned())
        }
    }
    let mut deserializer = serde_json::Deserializer::from_slice(data);
    let value = deserializer.deserialize_bytes(Name).ok()?;
    deserializer.end().ok()?;
    Some(value)
}

pub(super) fn normalize_phone(value: &str, country_code: u16) -> Option<Private> {
    let value = value.trim();
    if value.is_empty() {
        return None;
    }
    let rest = value.strip_prefix('+').unwrap_or(value);
    if !rest
        .bytes()
        .all(|b| b.is_ascii_digit() || matches!(b, b' ' | b'-' | b'(' | b')' | b'.'))
    {
        return Some(Private::new(value.to_owned()));
    }
    let digits = Private::new(rest.chars().filter(char::is_ascii_digit).collect());
    if digits.is_empty() {
        return Some(Private::new(value.to_owned()));
    }
    let mut normalized = Private::new(String::from("+"));
    if value.starts_with('+') {
        normalized.push_str(&digits);
    } else if let Some(international) = digits.strip_prefix("00") {
        normalized.push_str(international);
    } else if country_code != 0 {
        use std::fmt::Write;
        write!(normalized, "{country_code}").expect("writing to a string cannot fail");
        normalized.push_str(digits.strip_prefix('0').unwrap_or(&digits));
    } else {
        normalized.push_str(&digits);
    }
    Some(normalized)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chat_body_never_enters_token_memory() {
        let mut line = Line::default();
        line.push(br#"{"chatItem":{"chatId":221,"dateSent":42,"incoming":{},"StandardMessage":{"text":{"body":"NEVER-READ"#);
        assert!(line.skip);
        assert_eq!(line.len, 0);
        assert!(line.scratch.iter().all(|byte| *byte == 0));
        // Deliberately broken JSON in the tail is opaque even across chunk boundaries.
        line.push(br#"\u!!!! NEVER-READ"#);
        assert!(line.scratch.iter().all(|byte| *byte == 0));
        assert!(matches!(line.take(), Record::Message(_, 42)));
    }
}
