//! Hybrid post-quantum TLS for the native HTTPS clients (CLI, Apple core, server outbound calls):
//! the `X25519MLKEM768` key exchange (TLS named group 0x11EC, draft-ietf-tls-ecdhe-mlkem), the
//! same hybrid that browsers, Go 1.24+ (Caddy) and Apple's TLS stack offer by default
//! (docs/reports/post-quantum.md §4.7).
//!
//! rustls ships the hybrid group only on aws-lc-rs, whose C sources carry OpenSSL/SSLeay licence
//! terms (incompatible with the planned AGPL-3.0, docs/reports/licence-agpl.md). This module
//! composes it from rustls's own `ring` X25519 group (which keeps ring's checks, such as
//! rejecting an all-zero shared secret) and libcrux's formally verified ML-KEM-768, exactly as
//! the draft specifies:
//!
//! - client share: ML-KEM-768 encapsulation key (1,184 bytes) ‖ X25519 public key (32)
//! - server share: ML-KEM-768 ciphertext (1,088 bytes) ‖ X25519 public key (32)
//! - shared secret: ML-KEM-768 shared secret (32) ‖ X25519 shared secret (32)
//!
//! [`provider`] prefers the hybrid and keeps plain X25519 and the NIST curves as fallbacks for
//! servers without it, so nothing that works today stops working.
use libcrux_ml_kem::mlkem768;
use rand::RngCore;
use rustls::crypto::{
    ring, ActiveKeyExchange, CompletedKeyExchange, CryptoProvider, SharedSecret, SupportedKxGroup,
};
use rustls::{Error, NamedGroup, PeerMisbehaved, ProtocolVersion};
use std::sync::Arc;
use zeroize::Zeroizing;

const MLKEM_PUBLIC: usize = 1184;
const MLKEM_CIPHERTEXT: usize = 1088;
const X25519_LEN: usize = 32;

/// The `X25519MLKEM768` hybrid key-exchange group.
#[derive(Debug)]
pub struct X25519MlKem768;

/// The hybrid group as a `'static` reference for a provider's `kx_groups`.
pub static X25519MLKEM768: &dyn SupportedKxGroup = &X25519MlKem768;

fn random<const N: usize>() -> Zeroizing<[u8; N]> {
    let mut out = Zeroizing::new([0u8; N]);
    rand::rngs::OsRng.fill_bytes(&mut out[..]);
    out
}

fn invalid() -> Error {
    PeerMisbehaved::InvalidKeyShare.into()
}

impl SupportedKxGroup for X25519MlKem768 {
    fn start(&self) -> Result<Box<dyn ActiveKeyExchange>, Error> {
        let x25519 = ring::kx_group::X25519.start()?;
        let (private, public) = mlkem768::generate_key_pair(*random::<64>()).into_parts();
        let mut share = Vec::with_capacity(MLKEM_PUBLIC + X25519_LEN);
        share.extend_from_slice(public.as_slice());
        share.extend_from_slice(x25519.pub_key());
        Ok(Box::new(Active {
            x25519,
            private: WipedKey(Box::new(private)),
            share,
        }))
    }

    /// The server side (unused by our clients; implemented so the group is complete and so the
    /// tests can run a full exchange).
    fn start_and_complete(&self, client_share: &[u8]) -> Result<CompletedKeyExchange, Error> {
        if client_share.len() != MLKEM_PUBLIC + X25519_LEN {
            return Err(invalid());
        }
        let (mlkem_share, x25519_share) = client_share.split_at(MLKEM_PUBLIC);
        let public = mlkem768::MlKem768PublicKey::try_from(mlkem_share).map_err(|_| invalid())?;
        if !mlkem768::validate_public_key(&public) {
            return Err(invalid());
        }
        let x25519 = ring::kx_group::X25519.start_and_complete(x25519_share)?;
        let (ciphertext, mlkem_secret) = mlkem768::encapsulate(&public, *random::<32>());
        let mlkem_secret = Zeroizing::new(mlkem_secret);
        let mut share = Vec::with_capacity(MLKEM_CIPHERTEXT + X25519_LEN);
        share.extend_from_slice(ciphertext.as_slice());
        share.extend_from_slice(&x25519.pub_key);
        let mut secret = Zeroizing::new(Vec::with_capacity(64));
        secret.extend_from_slice(&mlkem_secret[..]);
        secret.extend_from_slice(x25519.secret.secret_bytes());
        Ok(CompletedKeyExchange {
            group: self.name(),
            pub_key: share,
            secret: SharedSecret::from(&secret[..]),
        })
    }

    fn name(&self) -> NamedGroup {
        NamedGroup::X25519MLKEM768
    }

    fn usable_for_version(&self, version: ProtocolVersion) -> bool {
        version == ProtocolVersion::TLSv1_3
    }
}

struct Active {
    x25519: Box<dyn ActiveKeyExchange>,
    private: WipedKey,
    share: Vec<u8>,
}

/// The ML-KEM private key, wiped on drop (libcrux's key type has no `Zeroize`).
struct WipedKey(Box<mlkem768::MlKem768PrivateKey>);

impl Drop for WipedKey {
    fn drop(&mut self) {
        zeroize::Zeroize::zeroize(&mut self.0[0..]);
    }
}

impl ActiveKeyExchange for Active {
    fn complete(self: Box<Self>, server_share: &[u8]) -> Result<SharedSecret, Error> {
        if server_share.len() != MLKEM_CIPHERTEXT + X25519_LEN {
            return Err(invalid());
        }
        let (ciphertext, x25519_share) = server_share.split_at(MLKEM_CIPHERTEXT);
        let ciphertext =
            mlkem768::MlKem768Ciphertext::try_from(ciphertext).map_err(|_| invalid())?;
        let mlkem_secret = Zeroizing::new(mlkem768::decapsulate(&self.private.0, &ciphertext));
        let x25519 = self.x25519.complete(x25519_share)?;
        let mut secret = Zeroizing::new(Vec::with_capacity(64));
        secret.extend_from_slice(&mlkem_secret[..]);
        secret.extend_from_slice(x25519.secret_bytes());
        Ok(SharedSecret::from(&secret[..]))
    }

    /// Lets rustls offer a plain X25519 share from the same key next to the hybrid one, so a
    /// server without the hybrid needs no extra round trip.
    fn hybrid_component(&self) -> Option<(NamedGroup, &[u8])> {
        Some((NamedGroup::X25519, self.x25519.pub_key()))
    }

    fn complete_hybrid_component(
        self: Box<Self>,
        peer_pub_key: &[u8],
    ) -> Result<SharedSecret, Error> {
        self.x25519.complete(peer_pub_key)
    }

    fn pub_key(&self) -> &[u8] {
        &self.share
    }

    fn group(&self) -> NamedGroup {
        NamedGroup::X25519MLKEM768
    }
}

/// rustls's `ring` provider with the hybrid group first.
pub fn provider() -> CryptoProvider {
    let mut provider = ring::default_provider();
    provider.kx_groups.insert(0, X25519MLKEM768);
    provider
}

/// A client config for `roots` that prefers `X25519MLKEM768` (TLS 1.3 and 1.2 allowed, as with
/// the default config). `alpn` lists the protocols to offer, e.g. `h2` and `http/1.1`.
pub fn client_config(roots: rustls::RootCertStore, alpn: &[&[u8]]) -> rustls::ClientConfig {
    let mut config = rustls::ClientConfig::builder_with_provider(Arc::new(provider()))
        .with_safe_default_protocol_versions()
        .expect("ring supports the default versions")
        .with_root_certificates(roots)
        .with_no_client_auth();
    config.alpn_protocols = alpn.iter().map(|p| p.to_vec()).collect();
    config
}

/// [`client_config`] with the Mozilla roots (`webpki-roots`), the roots reqwest's `rustls-tls`
/// uses, so switching a client to the hybrid changes nothing else about certificate checks.
pub fn webpki_client_config(alpn: &[&[u8]]) -> rustls::ClientConfig {
    client_config(
        rustls::RootCertStore::from_iter(webpki_roots::TLS_SERVER_ROOTS.iter().cloned()),
        alpn,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn client_and_server_halves_agree_and_tampering_fails() {
        let client = X25519MLKEM768.start().unwrap();
        assert_eq!(client.pub_key().len(), 1216);
        assert_eq!(client.group(), NamedGroup::X25519MLKEM768);
        let server = X25519MLKEM768.start_and_complete(client.pub_key()).unwrap();
        assert_eq!(server.pub_key.len(), 1120);
        let mut bad = server.pub_key.clone();
        bad[10] ^= 1;
        let secret = client.complete(&server.pub_key).unwrap();
        assert_eq!(secret.secret_bytes(), server.secret.secret_bytes());
        assert_eq!(secret.secret_bytes().len(), 64);

        // A flipped ciphertext bit gives a different (implicitly rejected) ML-KEM secret.
        let client = X25519MLKEM768.start().unwrap();
        let server = X25519MLKEM768.start_and_complete(client.pub_key()).unwrap();
        let mut tampered = server.pub_key.clone();
        tampered[10] ^= 1;
        let secret = client.complete(&tampered).unwrap();
        assert_ne!(secret.secret_bytes(), server.secret.secret_bytes());
        // Wrong lengths are refused.
        let client = X25519MLKEM768.start().unwrap();
        assert!(client.complete(&bad[..100]).is_err());
        assert!(X25519MLKEM768.start_and_complete(&[0u8; 32]).is_err());
    }

    #[test]
    fn an_all_zero_x25519_share_is_refused() {
        // The X25519 half keeps ring's low-order point check.
        let client = X25519MLKEM768.start().unwrap();
        let server = X25519MLKEM768.start_and_complete(client.pub_key()).unwrap();
        let mut share = server.pub_key.clone();
        share[MLKEM_CIPHERTEXT..].fill(0);
        assert!(client.complete(&share).is_err());
    }

    #[test]
    fn the_hybrid_is_offered_first() {
        let provider = provider();
        assert_eq!(provider.kx_groups[0].name(), NamedGroup::X25519MLKEM768);
        assert!(provider
            .kx_groups
            .iter()
            .any(|g| g.name() == NamedGroup::X25519));
    }
}
