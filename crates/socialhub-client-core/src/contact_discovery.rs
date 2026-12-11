//! Device-only matching against a pluggable bucket retrieval protocol.
use crate::{decoded, encoded, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use socialhub_crypto::contact_discovery::{BlindedHandle, Digest32};
use std::collections::{BTreeMap, BTreeSet};

impl<T: Transport> Client<T> {
    /// Compute keyed digests locally after sending randomized VOPRF points. The pinned key
    /// belongs to the active registry epoch and must come from trusted client configuration.
    pub fn evaluate_discovery_handles(
        &mut self,
        inputs: &[&str],
        pinned_key: &[u8; 32],
    ) -> Result<Vec<Digest32>> {
        ensure!((1..=64).contains(&inputs.len()), "invalid_discovery_batch");
        let blinds = inputs
            .iter()
            .map(|input| BlindedHandle::new(input.as_bytes()))
            .collect::<Result<Vec<_>>>()?;
        let blinded: Vec<_> = blinds.iter().map(|(_, point)| encoded(point)).collect();
        let reply = self.post_json("/contact-discovery/evaluate", json!({ "blinded": blinded }))?;
        let reply = reply.as_array().context("invalid_discovery_evaluation")?;
        ensure!(reply.len() == inputs.len(), "invalid_discovery_evaluation");
        blinds
            .into_iter()
            .zip(reply)
            .map(|((blind, _), evaluation)| {
                blind.finish(
                    &decoded(&evaluation["point"])?,
                    &decoded(&evaluation["proof"])?,
                    pinned_key,
                )
            })
            .collect()
    }

    /// Scan canonical handles without forwarding local IDs or complete digests to the transport.
    /// Use the same trusted key and bucket geometry for the full check.
    pub fn discover_contacts<L: BucketLookup>(
        &mut self,
        contacts: impl IntoIterator<Item = (String, String)>,
        pinned_key: &[u8; 32],
        prefix_bits: u8,
        lookup: &mut L,
    ) -> Result<Vec<ContactMatch<L::Connect>>> {
        ensure!((1..=16).contains(&prefix_bits), "invalid_discovery_prefix");
        let mut handles = BTreeMap::<_, BTreeSet<_>>::new();
        for (id, canonical) in contacts {
            handles.entry(canonical).or_default().insert(id);
        }
        let handles: Vec<_> = handles.into_iter().collect();
        let mut digests = Vec::new();
        for batch in handles.chunks(64) {
            let inputs: Vec<_> = batch.iter().map(|(input, _)| input.as_str()).collect();
            for ((_, ids), digest) in batch
                .iter()
                .zip(self.evaluate_discovery_handles(&inputs, pinned_key)?)
            {
                digests.extend(ids.iter().map(|id| (id.clone(), digest)));
            }
        }
        match_contacts(lookup, prefix_bits, digests)
    }

    /// Initial and weekly checks use the device's encrypted journal. Import can mark a check
    /// due while offline. A successful scan is recorded only after the caller handles the result.
    pub fn contact_discovery_due(&self) -> bool {
        const WEEK_MS: u64 = 7 * 24 * 60 * 60 * 1000;
        let now = (self.wall_clock)();
        let state = &self.state["contact_discovery"];
        state["import_pending"] == true
            || state["last_checked_ms"]
                .as_u64()
                .is_none_or(|last| now < last || now - last >= WEEK_MS)
    }

    pub fn complete_contact_discovery_check(&mut self) -> Result<()> {
        self.state["contact_discovery"] = json!({ "last_checked_ms": (self.wall_clock)() });
        self.persist()
    }

    /// The API contact projection is produced by the local journal. Discard its names, notes,
    /// links and other fields before computing any lookup request.
    pub fn saved_discovery_handles(&mut self) -> Result<Vec<(String, String)>> {
        let local = self.contacts_list()?;
        let mut handles = Vec::new();
        for row in local.as_array().context("invalid_contacts")? {
            let id = crate::text(&row["id"])?;
            if let Some(phone) = row["phone"].as_str().and_then(phone_input) {
                handles.push((id.to_owned(), phone));
            }
            for account in row["accounts"].as_array().into_iter().flatten() {
                if let Some(phone) = account["phone"].as_str().and_then(phone_input) {
                    handles.push((id.to_owned(), phone));
                }
                if let (Some(platform), Some(handle)) =
                    (account["platform"].as_str(), account["handle"].as_str())
                {
                    if let Some(username) = username_input(platform, handle) {
                        handles.push((id.to_owned(), username));
                    }
                }
            }
        }
        Ok(handles)
    }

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
    if digits.starts_with('0') {
        return None;
    }
    crate::links::digits_to_phone(&digits)
        .map(|phone| format!("socialhub/contact-handle/v1\0phone\0{phone}"))
}

pub fn username_input(platform: &str, raw: &str) -> Option<String> {
    let value = raw.trim().strip_prefix('@').unwrap_or(raw.trim());
    let valid = match platform {
        "instagram" => crate::links::instagram_username(value),
        "telegram" => crate::links::telegram_username(value),
        "signal" => crate::links::signal_username(value),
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
