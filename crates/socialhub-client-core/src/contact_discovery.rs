//! Device-only matching against a pluggable bucket retrieval protocol.
use crate::{decoded, encoded, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use socialhub_crypto::{
    contact_buckets::{lookup_plan, prefix, read_bucket, LookupPermit, REQUEST_BYTES},
    contact_discovery::{BlindedHandle, Digest32, HandleMaterial, ACCOUNT_BOX_BYTES},
};
use std::collections::{BTreeMap, BTreeSet, VecDeque};

/// One blinded input: its handle, the blinded element and the server's evaluation.
type BlindedEvaluation = (BlindedHandle, Vec<u8>, Vec<u8>);

impl<T: Transport> Client<T> {
    /// Compute keyed digests locally after sending randomized VOPRF points. The pinned key
    /// belongs to the active registry epoch and must come from trusted client configuration.
    pub fn evaluate_discovery_handles(
        &mut self,
        inputs: &[&str],
        pinned_key: &[u8; 32],
    ) -> Result<Vec<Digest32>> {
        let reply = self.blinded_evaluations(
            "/contact-discovery/evaluate",
            None,
            inputs.iter().map(|value| value.as_bytes()),
        )?;
        reply
            .into_iter()
            .map(|(blind, point, proof)| blind.finish(&point, &proof, pinned_key))
            .collect()
    }

    fn blinded_evaluations<'a>(
        &mut self,
        path: &str,
        permit_epoch: Option<u64>,
        inputs: impl IntoIterator<Item = &'a [u8]>,
    ) -> Result<Vec<BlindedEvaluation>> {
        let blinds = inputs
            .into_iter()
            .map(BlindedHandle::new)
            .collect::<Result<Vec<_>>>()?;
        ensure!((1..=64).contains(&blinds.len()), "invalid_discovery_batch");
        let blinded: Vec<_> = blinds.iter().map(|(_, point)| encoded(point)).collect();
        let mut packet = json!({ "blinded": blinded });
        if let Some(epoch) = permit_epoch {
            packet["epoch"] = json!(epoch);
        }
        let reply = self.post_json(path, packet)?;
        let reply = reply.as_array().context("invalid_discovery_evaluation")?;
        ensure!(reply.len() == blinds.len(), "invalid_discovery_evaluation");
        blinds
            .into_iter()
            .zip(reply)
            .map(|((blind, _), evaluation)| {
                Ok((
                    blind,
                    decoded(&evaluation["point"])?,
                    decoded(&evaluation["proof"])?,
                ))
            })
            .collect()
    }

    /// Issue unlinkable, one-use bearer permits. Keep issuance and redemption separate.
    /// The caller supplies the pinned issuer key and the current public epoch.
    pub fn issue_discovery_permits(
        &mut self,
        epoch: u64,
        pinned_issuer: &[u8; 32],
        count: usize,
    ) -> Result<Vec<LookupPermit>> {
        ensure!((1..=21).contains(&count), "invalid_discovery_batch");
        let inputs: Vec<_> = (0..count).map(|_| LookupPermit::new_input(epoch)).collect();
        let reply = self.blinded_evaluations(
            "/contact-discovery/permits",
            Some(epoch),
            inputs.iter().map(|(_, input)| input.as_slice()),
        )?;
        inputs
            .into_iter()
            .zip(reply)
            .map(|((nonce, _), (blind, point, proof))| {
                Ok(LookupPermit {
                    epoch,
                    nonce,
                    tag: blind.finish(&point, &proof, pinned_issuer)?,
                })
            })
            .collect()
    }

    pub fn evaluate_discovery_material(
        &mut self,
        inputs: &[&str],
        pinned_key: &[u8; 32],
    ) -> Result<Vec<HandleMaterial>> {
        let reply = self.blinded_evaluations(
            "/contact-discovery/evaluate",
            None,
            inputs.iter().map(|value| value.as_bytes()),
        )?;
        reply
            .into_iter()
            .map(|(blind, point, proof)| blind.finish_material(&point, &proof, pinned_key))
            .collect()
    }

    /// Search with any bucket implementation carrying account boxes. Only locally matched
    /// entries are opened, with the input-specific key retained from blinded evaluation.
    pub fn discover_contact_accounts<L: BucketLookup<Connect = [u8; ACCOUNT_BOX_BYTES]>>(
        &mut self,
        contacts: impl IntoIterator<Item = (String, String)>,
        pinned_key: &[u8; 32],
        prefix_bits: u8,
        lookup: &mut L,
    ) -> Result<Vec<(String, uuid::Uuid)>> {
        let handles = group_handles(contacts);
        let mut digests = Vec::new();
        let mut materials = BTreeMap::new();
        for batch in handles.chunks(64) {
            let inputs: Vec<_> = batch.iter().map(|(input, _)| input.as_str()).collect();
            for ((_, ids), material) in batch
                .iter()
                .zip(self.evaluate_discovery_material(&inputs, pinned_key)?)
            {
                digests.extend(ids.iter().map(|id| (id.clone(), material.digest)));
                materials.insert(material.digest, material);
            }
        }
        let matches = match_contacts(lookup, prefix_bits, digests)?;
        Ok(matches
            .into_iter()
            .filter_map(|row| {
                let id = materials.get(&row.digest)?.open(&row.connect)?;
                Some((row.contact_id, uuid::Uuid::from_bytes(id)))
            })
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect())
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
        let handles = group_handles(contacts);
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

    /// Reuse a device-local secret across scans so repeated lookups keep the same cover set.
    pub fn contact_discovery_cover_seed(&mut self) -> Result<[u8; 32]> {
        if self.state["contact_discovery_cover"].is_null() {
            self.state["contact_discovery_cover"] =
                crate::crypto(json!({}), "random_key")?["key"].clone();
            self.persist()?;
        }
        decoded(&self.state["contact_discovery_cover"])?
            .try_into()
            .map_err(|_| anyhow::anyhow!("invalid_contact_discovery_cover"))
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

fn group_handles(
    contacts: impl IntoIterator<Item = (String, String)>,
) -> Vec<(String, BTreeSet<String>)> {
    let mut handles = BTreeMap::<_, BTreeSet<_>>::new();
    for (id, canonical) in contacts {
        handles.entry(canonical).or_default().insert(id);
    }
    handles.into_iter().collect()
}

/// This transport has no access to account sessions, cookies, device IDs or saved contacts.
pub trait AnonymousBucketTransport {
    fn lookup(&mut self, request: [u8; REQUEST_BYTES]) -> Result<Vec<u8>>;
}

pub struct PlainBucketLookup<T> {
    transport: T,
    prefix_bits: u8,
    permits: VecDeque<LookupPermit>,
    cover_seed: [u8; 32],
}

impl<T> PlainBucketLookup<T> {
    pub fn new(
        transport: T,
        prefix_bits: u8,
        permits: Vec<LookupPermit>,
        cover_seed: [u8; 32],
    ) -> Self {
        Self {
            transport,
            prefix_bits,
            permits: permits.into(),
            cover_seed,
        }
    }
}

impl<T: AnonymousBucketTransport> BucketLookup for PlainBucketLookup<T> {
    type Connect = [u8; ACCOUNT_BOX_BYTES];

    fn fetch(&mut self, indices: &[u16]) -> Result<BTreeMap<u16, Vec<BucketEntry<Self::Connect>>>> {
        let plan = lookup_plan(indices.iter().copied(), self.prefix_bits, &self.cover_seed)?;
        ensure!(
            self.permits.len() >= plan.len(),
            "contact_discovery_permits_exhausted"
        );
        let mut result = BTreeMap::new();
        for (real, indices) in plan {
            let permit = self
                .permits
                .pop_front()
                .context("contact_discovery_permits_exhausted")?;
            let response = self.transport.lookup(permit.request(indices))?;
            let mut input = response.as_slice();
            for index in indices {
                let entries = read_bucket(&mut input)?;
                if index == real {
                    let entries = entries
                        .map(|entry| {
                            ensure!(
                                prefix(&entry.digest, self.prefix_bits)? == index,
                                "wrong_discovery_bucket"
                            );
                            Ok(BucketEntry {
                                digest: entry.digest,
                                connect: entry.account_box,
                            })
                        })
                        .collect::<Result<Vec<_>>>()?;
                    result.insert(index, entries);
                }
            }
            ensure!(input.is_empty(), "invalid_discovery_bucket_trailer");
        }
        Ok(result)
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
    digest: Digest32,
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
                    digest: entry.digest,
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
