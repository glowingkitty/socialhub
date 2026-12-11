//! Keyed contact digests using RFC 9497 VOPRF, ristretto255-SHA512.
use anyhow::Result;
use rand::rngs::OsRng;
use sha2::{Digest, Sha256};
use voprf::{BlindedElement, EvaluationElement, Proof, Ristretto255, VoprfClient, VoprfServer};

pub type Digest32 = [u8; 32];

pub struct BlindedHandle {
    state: VoprfClient<Ristretto255>,
    input: zeroize::Zeroizing<Vec<u8>>,
}
pub struct DiscoveryKey(VoprfServer<Ristretto255>);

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
        let point = EvaluationElement::deserialize(evaluation)?;
        let proof = Proof::deserialize(proof)?;
        let key = <Ristretto255 as voprf::Group>::deserialize_elem(public_key)?;
        Ok(digest(&self.state.finalize(
            &self.input,
            &point,
            &proof,
            key,
        )?))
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
