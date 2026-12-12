//! Binary format for opaque, large saved-contact buckets.
use crate::contact_discovery::{Digest32, ACCOUNT_BOX_BYTES};
use anyhow::{ensure, Result};
use hmac::{Hmac, Mac};
use rand::{
    rngs::{OsRng, StdRng},
    seq::SliceRandom,
    SeedableRng,
};
use sha2::Sha256;
use std::collections::BTreeSet;

pub const MIN_BUCKET_ENTRIES: usize = 2_000;
pub const MAX_BUCKET_ENTRIES: usize = 8_192;
pub const ENTRY_BYTES: usize = 32 + ACCOUNT_BOX_BYTES;
pub const BUCKETS_PER_LOOKUP: usize = 3;
pub const MIN_PREFIX_BITS: u8 = 2;
pub const MAX_PREFIX_BITS: u8 = 10;

#[derive(Clone, Copy)]
pub struct OpaqueEntry {
    pub digest: Digest32,
    pub account_box: [u8; ACCOUNT_BOX_BYTES],
}

impl OpaqueEntry {
    pub fn to_bytes(self) -> [u8; ENTRY_BYTES] {
        let mut output = [0; ENTRY_BYTES];
        output[..32].copy_from_slice(&self.digest);
        output[32..].copy_from_slice(&self.account_box);
        output
    }

    pub fn from_bytes(bytes: &[u8; ENTRY_BYTES]) -> Self {
        Self {
            digest: bytes[..32].try_into().expect("fixed digest length"),
            account_box: bytes[32..].try_into().expect("fixed box length"),
        }
    }
}

pub fn bucket_count(prefix_bits: u8) -> Result<u16> {
    ensure!(
        (MIN_PREFIX_BITS..=MAX_PREFIX_BITS).contains(&prefix_bits),
        "invalid_discovery_prefix"
    );
    Ok(1 << prefix_bits)
}

pub fn prefix(digest: &Digest32, prefix_bits: u8) -> Result<u16> {
    bucket_count(prefix_bits)?;
    Ok(u16::from_be_bytes([digest[0], digest[1]]) >> (16 - prefix_bits))
}

/// One real bucket plus two distinct uniform decoys, with the real position shuffled.
pub fn lookup_indices(
    real: u16,
    prefix_bits: u8,
    cover_seed: &[u8; 32],
) -> Result<[u16; BUCKETS_PER_LOOKUP]> {
    let count = bucket_count(prefix_bits)?;
    ensure!(real < count, "invalid_discovery_bucket");
    let candidates: Vec<_> = (0..count).filter(|index| *index != real).collect();
    let mut hmac = Hmac::<Sha256>::new_from_slice(cover_seed).expect("fixed key");
    hmac.update(b"socialhub/contact-bucket-cover/v1\0");
    hmac.update(&[prefix_bits]);
    hmac.update(&real.to_be_bytes());
    let mut cover_rng = StdRng::from_seed(hmac.finalize().into_bytes().into());
    let mut decoys = candidates.choose_multiple(&mut cover_rng, BUCKETS_PER_LOOKUP - 1);
    let mut indices = [real, *decoys.next().unwrap(), *decoys.next().unwrap()];
    indices.shuffle(&mut OsRng);
    Ok(indices)
}

/// Plan all requests independently of the responses and shuffle the order of the real reads.
pub fn lookup_plan(
    indices: impl IntoIterator<Item = u16>,
    prefix_bits: u8,
    cover_seed: &[u8; 32],
) -> Result<Vec<(u16, [u16; BUCKETS_PER_LOOKUP])>> {
    let mut real: Vec<_> = indices
        .into_iter()
        .collect::<BTreeSet<_>>()
        .into_iter()
        .collect();
    real.shuffle(&mut OsRng);
    real.into_iter()
        .map(|index| Ok((index, lookup_indices(index, prefix_bits, cover_seed)?)))
        .collect()
}

pub fn validate_indices(indices: &[u16; BUCKETS_PER_LOOKUP], prefix_bits: u8) -> Result<()> {
    let count = bucket_count(prefix_bits)?;
    ensure!(
        indices.iter().all(|index| *index < count)
            && BTreeSet::from(*indices).len() == BUCKETS_PER_LOOKUP,
        "invalid_discovery_bucket"
    );
    Ok(())
}

/// Length-prefix keeps responses binary. Both sides can enforce bounds before copying.
pub fn append_bucket(out: &mut Vec<u8>, bucket: &[u8]) -> Result<()> {
    let size = bucket.len() / ENTRY_BYTES;
    ensure!(
        bucket.len().is_multiple_of(ENTRY_BYTES)
            && (MIN_BUCKET_ENTRIES..=MAX_BUCKET_ENTRIES).contains(&size),
        "invalid_discovery_bucket_size"
    );
    out.extend_from_slice(&(size as u16).to_be_bytes());
    out.extend_from_slice(bucket);
    Ok(())
}

pub fn read_bucket<'a>(input: &mut &'a [u8]) -> Result<impl Iterator<Item = OpaqueEntry> + 'a> {
    let (header, rest) = input
        .split_at_checked(2)
        .ok_or_else(|| anyhow::anyhow!("invalid_discovery_bucket_size"))?;
    let size = usize::from(u16::from_be_bytes([header[0], header[1]]));
    ensure!(
        (MIN_BUCKET_ENTRIES..=MAX_BUCKET_ENTRIES).contains(&size),
        "invalid_discovery_bucket_size"
    );
    let (entries, rest) = rest
        .split_at_checked(size * ENTRY_BYTES)
        .ok_or_else(|| anyhow::anyhow!("invalid_discovery_bucket_size"))?;
    *input = rest;
    Ok(entries
        .as_chunks::<ENTRY_BYTES>()
        .0
        .iter()
        .map(OpaqueEntry::from_bytes))
}

pub const PERMIT_EPOCH_SECONDS: u64 = 3_600;
pub const PERMIT_BYTES: usize = 8 + 32 + 32;
pub const REQUEST_BYTES: usize = PERMIT_BYTES + BUCKETS_PER_LOOKUP * 2;

pub struct LookupPermit {
    pub epoch: u64,
    pub nonce: [u8; 32],
    pub tag: Digest32,
}

impl LookupPermit {
    pub fn input(epoch: u64, nonce: &[u8; 32]) -> Vec<u8> {
        let mut input = b"socialhub/contact-bucket-permit/v1\0".to_vec();
        input.extend_from_slice(&epoch.to_be_bytes());
        input.extend_from_slice(nonce);
        input
    }

    pub fn new_input(epoch: u64) -> ([u8; 32], Vec<u8>) {
        use rand::RngCore;
        let mut nonce = [0; 32];
        OsRng.fill_bytes(&mut nonce);
        (nonce, Self::input(epoch, &nonce))
    }

    pub fn request(&self, indices: [u16; BUCKETS_PER_LOOKUP]) -> [u8; REQUEST_BYTES] {
        let mut result = [0; REQUEST_BYTES];
        result[..8].copy_from_slice(&self.epoch.to_be_bytes());
        result[8..40].copy_from_slice(&self.nonce);
        result[40..PERMIT_BYTES].copy_from_slice(&self.tag);
        for (entry, encoded) in indices
            .iter()
            .zip(result[PERMIT_BYTES..].as_chunks_mut::<2>().0)
        {
            *encoded = entry.to_be_bytes();
        }
        result
    }

    pub fn parse(request: [u8; REQUEST_BYTES]) -> (Self, [u16; BUCKETS_PER_LOOKUP]) {
        let permit = Self {
            epoch: u64::from_be_bytes(request[..8].try_into().unwrap()),
            nonce: request[8..40].try_into().unwrap(),
            tag: request[40..PERMIT_BYTES].try_into().unwrap(),
        };
        let indices = std::array::from_fn(|i| {
            let at = PERMIT_BYTES + i * 2;
            u16::from_be_bytes([request[at], request[at + 1]])
        });
        (permit, indices)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn requests_always_mix_two_distinct_decoys() {
        for size in [2, 5] {
            for real in 0..(1 << size) {
                let indices = lookup_indices(real, size, &[12; 32]).unwrap();
                let again = lookup_indices(real, size, &[12; 32]).unwrap();
                assert_eq!(BTreeSet::from(indices), BTreeSet::from(again));
                assert!(indices.contains(&real));
                validate_indices(&indices, size).unwrap();
            }
        }
        let plan = lookup_plan([1, 0, 1, 2, 3], 2, &[12; 32]).unwrap();
        assert_eq!(
            plan.iter().map(|(real, _)| *real).collect::<BTreeSet<_>>(),
            BTreeSet::from([0, 1, 2, 3])
        );
        assert!(plan.iter().all(|(real, queries)| queries.contains(real)));
        assert!(validate_indices(&[0, 0, 1], 2).is_err());
    }
}
