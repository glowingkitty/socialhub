//! Keyed contact digests using RFC 9497 VOPRF, ristretto255-SHA512.
use aes_gcm::{
    aead::{Aead, Payload},
    Aes256Gcm, KeyInit, Nonce,
};
use anyhow::{anyhow, Result};
use hkdf::Hkdf;
use rand::rngs::OsRng;
use rand::RngCore;
use sha2::{Digest, Sha256};
use voprf::{BlindedElement, EvaluationElement, Proof, Ristretto255, VoprfClient, VoprfServer};

pub type Digest32 = [u8; 32];

pub struct BlindedHandle {
    state: VoprfClient<Ristretto255>,
    input: zeroize::Zeroizing<Vec<u8>>,
}
pub struct DiscoveryKey(VoprfServer<Ristretto255>);

/// The public digest does not contain the separate key used to open the box.
pub struct HandleMaterial {
    pub digest: Digest32,
    box_key: zeroize::Zeroizing<[u8; 32]>,
}

pub const ACCOUNT_BOX_BYTES: usize = 44;

impl HandleMaterial {
    fn new(input: &[u8], output: &[u8]) -> Result<Self> {
        let mut key = zeroize::Zeroizing::new([0; 32]);
        Hkdf::<Sha256>::new(Some(input), output)
            .expand(b"socialhub/contact-account-box/v1", &mut *key)
            .map_err(|_| anyhow!("invalid_contact_box_key"))?;
        Ok(Self {
            digest: digest(output),
            box_key: key,
        })
    }

    pub fn seal(&self, account_id: &[u8; 16]) -> Result<[u8; ACCOUNT_BOX_BYTES]> {
        let mut nonce = [0; 12];
        OsRng.fill_bytes(&mut nonce);
        let cipher = Aes256Gcm::new((&*self.box_key).into());
        let sealed = cipher
            .encrypt(
                Nonce::from_slice(&nonce),
                Payload {
                    msg: account_id,
                    aad: &self.digest,
                },
            )
            .map_err(|_| anyhow!("contact_box_seal_failed"))?;
        let mut bytes = [0; ACCOUNT_BOX_BYTES];
        bytes[..12].copy_from_slice(&nonce);
        bytes[12..].copy_from_slice(&sealed);
        Ok(bytes)
    }

    pub fn open(&self, bytes: &[u8; ACCOUNT_BOX_BYTES]) -> Option<[u8; 16]> {
        let cipher = Aes256Gcm::new((&*self.box_key).into());
        let plain = cipher
            .decrypt(
                Nonce::from_slice(&bytes[..12]),
                Payload {
                    msg: &bytes[12..],
                    aad: &self.digest,
                },
            )
            .ok()?;
        plain.try_into().ok()
    }
}

impl BlindedHandle {
    pub fn new(input: &[u8]) -> Result<(Self, [u8; 32])> {
        let blind = VoprfClient::<Ristretto255>::blind(input, &mut OsRng)?;
        Ok((
            Self {
                state: blind.state,
                input: zeroize::Zeroizing::new(input.to_vec()),
            },
            blind.message.serialize().into(),
        ))
    }

    pub fn finish(self, evaluation: &[u8], proof: &[u8], public_key: &[u8]) -> Result<Digest32> {
        Ok(self.finish_material(evaluation, proof, public_key)?.digest)
    }

    pub fn finish_material(
        self,
        evaluation: &[u8],
        proof: &[u8],
        public_key: &[u8],
    ) -> Result<HandleMaterial> {
        let point = EvaluationElement::deserialize(evaluation)?;
        let proof = Proof::deserialize(proof)?;
        let key = <Ristretto255 as voprf::Group>::deserialize_elem(public_key)?;
        let output = zeroize::Zeroizing::new(<[u8; 64]>::from(self.state.finalize(
            &self.input,
            &point,
            &proof,
            key,
        )?));
        HandleMaterial::new(&self.input, &*output)
    }
}

impl DiscoveryKey {
    pub fn from_seed(seed: &[u8; 32]) -> Result<Self> {
        Ok(Self(VoprfServer::new_from_seed(
            seed,
            b"socialhub/contact-discovery/v1",
        )?))
    }

    pub fn public_key(&self) -> [u8; 32] {
        <Ristretto255 as voprf::Group>::serialize_elem(self.0.get_public_key()).into()
    }

    pub fn evaluate_blind(&self, blinded: &[u8]) -> Result<([u8; 32], [u8; 64])> {
        let blinded = BlindedElement::deserialize(blinded)?;
        let evaluated = self.0.blind_evaluate(&mut OsRng, &blinded);
        Ok((
            evaluated.message.serialize().into(),
            evaluated.proof.serialize().into(),
        ))
    }

    /// The caller must establish consent and ownership before indexing this value.
    pub fn enrolled_digest(&self, verified_input: &[u8]) -> Result<Digest32> {
        Ok(digest(&self.0.evaluate(verified_input)?))
    }
}

/// A dedicated key schedule. An issuance key can only mint permits for its bound epoch.
pub struct PermitKeySchedule(zeroize::Zeroizing<[u8; 32]>);

impl PermitKeySchedule {
    pub fn new(seed: [u8; 32]) -> Self {
        Self(zeroize::Zeroizing::new(seed))
    }

    pub fn key(&self, epoch: u64) -> Result<DiscoveryKey> {
        let mut info = b"socialhub/contact-bucket-issuer/v2\0".to_vec();
        info.extend_from_slice(&epoch.to_be_bytes());
        Ok(DiscoveryKey(VoprfServer::new_from_seed(&*self.0, &info)?))
    }
}

fn digest(output: &[u8]) -> Digest32 {
    let mut hash = Sha256::new();
    hash.update(b"socialhub/contact-digest/v1\0");
    hash.update(output);
    hash.finalize().into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn blinded_lookup_matches_enrollment_but_rejects_another_key() {
        let input = b"socialhub/contact-handle/v1\0phone\0+12025550123";
        let server = DiscoveryKey::from_seed(&[21; 32]).unwrap();
        let other = DiscoveryKey::from_seed(&[42; 32]).unwrap();
        let (client, blinded) = BlindedHandle::new(input).unwrap();
        let (_, second) = BlindedHandle::new(input).unwrap();
        let expected = server.enrolled_digest(input).unwrap();
        let (evaluated, proof) = server.evaluate_blind(&blinded).unwrap();
        assert_ne!(blinded, second);
        assert_ne!(blinded, expected);
        assert_eq!(
            client
                .finish(&evaluated, &proof, &server.public_key())
                .unwrap(),
            expected
        );
        let (client, blinded) = BlindedHandle::new(input).unwrap();
        let (evaluated, proof) = server.evaluate_blind(&blinded).unwrap();
        assert!(client
            .finish(&evaluated, &proof, &other.public_key())
            .is_err());
    }
}
