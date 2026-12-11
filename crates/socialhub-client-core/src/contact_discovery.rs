//! Device-only matching against a pluggable bucket retrieval protocol.
use crate::{Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};
use socialhub_crypto::contact_discovery::Digest32;
use std::collections::{BTreeMap, BTreeSet};

impl<T: Transport> Client<T> {
    pub fn contact_discovery_settings(&mut self) -> Result<Value> {
        self.get("/settings/contact-discovery")
    }

    pub fn set_contact_discovery(&mut self, enabled: bool) -> Result<Value> {
        self.call(
            "PUT",
            "/settings/contact-discovery",
            Some(json!({ "enabled": enabled })),
            BTreeMap::new(),
        )
    }
}

/// Produce the same canonical input for verified enrollment and an on-device lookup.
/// Accept only explicit international numbers. Country inference belongs to the importer.
pub fn phone_input(raw: &str) -> Option<String> {
    let raw = raw.trim().strip_prefix('+')?;
    let mut digits = String::new();
    for ch in raw.chars() {
        match ch {
            '0'..='9' => digits.push(ch),
            ' ' | '\u{a0}' | '\u{202f}' | '-' | '.' | '(' | ')' => {}
            _ => return None,
        }
    }
    ((2..=15).contains(&digits.len()) && !digits.starts_with('0'))
        .then(|| format!("socialhub/contact-handle/v1\0phone\0+{digits}"))
}

pub fn username_input(platform: &str, raw: &str) -> Option<String> {
    let value = raw.trim().strip_prefix('@').unwrap_or(raw.trim());
    let valid = match platform {
        "instagram" => {
            (1..=30).contains(&value.len())
                && value
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.'))
        }
        "telegram" => {
            (1..=32).contains(&value.len())
                && value
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'_')
        }
        "signal" => value.split_once('.').is_some_and(|(name, suffix)| {
            (3..=32).contains(&name.len())
                && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
                && (2..=9).contains(&suffix.len())
                && suffix.bytes().all(|b| b.is_ascii_digit())
        }),
        _ => false,
    };
    valid.then(|| {
        format!(
            "socialhub/contact-handle/v1\0{platform}\0{}",
            value.to_ascii_lowercase()
        )
    })
}

pub struct BucketEntry<Connect> {
    pub digest: Digest32,
    pub connect: Connect,
}

/// The transport receives bucket indices alone. It can pad plain requests with decoys or
/// turn each index into a PIR query. The full digest and contact ID never cross this interface.
pub trait BucketLookup {
    type Connect: Clone;
    fn fetch(&mut self, indices: &[u16]) -> Result<BTreeMap<u16, Vec<BucketEntry<Self::Connect>>>>;
}

pub struct ContactMatch<Connect> {
    pub contact_id: String,
    pub connect: Connect,
}

/// Detect exact matches in the returned buckets. Repeated handles pointing to the same contact
/// are collapsed by the caller when it presents a single notice for that local record.
pub fn match_contacts<L: BucketLookup>(
    transport: &mut L,
    prefix_bits: u8,
    contacts: impl IntoIterator<Item = (String, Digest32)>,
) -> Result<Vec<ContactMatch<L::Connect>>> {
    ensure!((1..=16).contains(&prefix_bits), "invalid_discovery_prefix");
    let prefix =
        |digest: &Digest32| u16::from_be_bytes([digest[0], digest[1]]) >> (16 - prefix_bits);
    let mut groups = BTreeMap::<_, BTreeMap<_, BTreeSet<_>>>::new();
    for (id, digest) in contacts {
        groups
            .entry(prefix(&digest))
            .or_default()
            .entry(digest)
            .or_default()
            .insert(id);
    }
    if groups.is_empty() {
        return Ok(Vec::new());
    }
    let indices: Vec<_> = groups.keys().copied().collect();
    let buckets = transport.fetch(&indices)?;
    let mut matches = Vec::new();
    for (index, digests) in groups {
        for entry in buckets.get(&index).into_iter().flatten() {
            if let Some(contacts) = digests.get(&entry.digest) {
                matches.extend(contacts.iter().map(|id| ContactMatch {
                    contact_id: id.clone(),
                    connect: entry.connect.clone(),
                }));
            }
        }
    }
    Ok(matches)
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Fixture;
    impl BucketLookup for Fixture {
        type Connect = &'static str;
        fn fetch(
            &mut self,
            indices: &[u16],
        ) -> Result<BTreeMap<u16, Vec<BucketEntry<Self::Connect>>>> {
            assert_eq!(indices, [3]);
            Ok(BTreeMap::from([(
                3,
                vec![
                    BucketEntry {
                        digest: [0xcc; 32],
                        connect: "collision",
                    },
                    BucketEntry {
                        digest: [0xc1; 32],
                        connect: "exact",
                    },
                ],
            )]))
        }
    }

    #[test]
    fn sends_unique_prefixes_and_matches_only_the_complete_digest() {
        let matches = match_contacts(
            &mut Fixture,
            2,
            [
                ("local-anna".into(), [0xc1; 32]),
                ("local-anna".into(), [0xc1; 32]),
                ("other-local-contact".into(), [0xc2; 32]),
            ],
        )
        .unwrap();
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].contact_id, "local-anna");
        assert_eq!(matches[0].connect, "exact");
    }

    #[test]
    fn namespaces_and_number_formats_are_unambiguous() {
        assert_eq!(
            phone_input("+1 (202) 555-0123"),
            phone_input("+12025550123")
        );
        assert!(phone_input("2025550123").is_none());
        assert!(phone_input("+12025550123 x12").is_none());
        assert_eq!(
            username_input("instagram", "@Anna"),
            username_input("instagram", "anna")
        );
        assert_ne!(
            username_input("instagram", "anna"),
            username_input("telegram", "anna")
        );
        assert!(username_input("signal", "anna.23").is_some());
        assert!(username_input("signal", "anna.2").is_none());
    }
}
