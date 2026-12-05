//! Outbound HTTPS from the server (object storage, push, moderation and CSAM checks, link
//! previews, AI checks): every client offers the hybrid post-quantum `X25519MLKEM768` TLS group
//! first, with the classical groups as fallback (docs/reports/post-quantum.md §4.7).

/// A `reqwest` client builder with the hybrid TLS configuration (HTTP/2 and HTTP/1.1 via ALPN).
pub fn builder() -> reqwest::ClientBuilder {
    reqwest::Client::builder().use_preconfigured_tls(socialhub_crypto::tls::webpki_client_config(
        &[b"h2", b"http/1.1"],
    ))
}

#[cfg(test)]
mod tests {
    #[test]
    fn the_hybrid_tls_configuration_is_accepted_by_reqwest() {
        // reqwest only accepts a rustls config of its own rustls version; a mismatch fails here.
        super::builder().build().unwrap();
    }
}
