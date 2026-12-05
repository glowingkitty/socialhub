//! Check that a server negotiates the hybrid `X25519MLKEM768` TLS group with our rustls group
//! (`socialhub_crypto::tls`). The probe offers *only* the hybrid, so a completed handshake proves
//! that both sides interoperate (share order, sizes and secret combination).
//!
//! `cargo run -p socialhub-crypto --features tls --example tls-probe -- <host> [<host>…]`
use rustls::crypto::CryptoProvider;
use std::io::{Read, Write};
use std::net::TcpStream;
use std::sync::Arc;

fn main() {
    let hosts: Vec<String> = std::env::args().skip(1).collect();
    assert!(!hosts.is_empty(), "usage: tls-probe <host>…");
    let mut failed = false;
    for host in hosts {
        match probe(&host) {
            Ok(group) => println!("{host}: negotiated {group}"),
            Err(e) => {
                failed = true;
                println!("{host}: FAILED {e}")
            }
        }
    }
    std::process::exit(failed as i32);
}

fn probe(host: &str) -> Result<String, Box<dyn std::error::Error>> {
    let mut provider: CryptoProvider = socialhub_crypto::tls::provider();
    provider.kx_groups = vec![socialhub_crypto::tls::X25519MLKEM768];
    let roots = rustls::RootCertStore::from_iter(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
    let config = rustls::ClientConfig::builder_with_provider(Arc::new(provider))
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .with_root_certificates(roots)
        .with_no_client_auth();
    let name = host.to_owned().try_into()?;
    let mut conn = rustls::ClientConnection::new(Arc::new(config), name)?;
    let mut sock = TcpStream::connect((host, 443))?;
    let mut tls = rustls::Stream::new(&mut conn, &mut sock);
    tls.write_all(
        format!("HEAD / HTTP/1.1\r\nHost: {host}\r\nConnection: close\r\n\r\n").as_bytes(),
    )?;
    let mut first = [0u8; 12];
    tls.read_exact(&mut first)?;
    let group = conn
        .negotiated_key_exchange_group()
        .map(|g| format!("{:?}", g.name()))
        .unwrap_or_default();
    Ok(format!(
        "{group} ({})",
        String::from_utf8_lossy(&first).trim()
    ))
}
