//! Call keys and the encrypted frame format (docs/specs/calls.md).
//!
//! Every key of a call comes from the chat's MLS archive key of one epoch (an MLS exporter
//! secret only that epoch's members hold). Calls only run in chats on the hybrid post-quantum
//! MLS suite (X-Wing key agreement, archive grants to X-Wing keys), which the client core checks
//! before it derives anything (docs/reports/post-quantum.md). The frame format is the one Apple's
//! WebRTC frame cryptor and LiveKit's E2EE use, so web, Apple and the group server interoperate:
//!
//! ```text
//! header (clear) ‖ AES-256-GCM(payload, aad = header) ‖ iv (12) ‖ 0x0C ‖ key index
//! ```
//!
//! The encoder and decoder here are the reference the tests check wire frames against; the
//! platforms run the same format in their media pipelines (WebCrypto in a transform worker,
//! `RTCFrameCryptor` on Apple).
use crate::{b64, bytes, string};
use aes_gcm::{
    aead::{Aead, KeyInit, Payload},
    Aes256Gcm, Nonce,
};
use anyhow::{ensure, Context, Result};
use hkdf::Hkdf;
use serde_json::{json, Value};
use sha2::Sha256;
use zeroize::Zeroizing;

pub const IV_LENGTH: usize = 12;
/// The salt the platforms' frame cryptors derive frame keys with (Apple: the key provider's
/// ratchet salt; web: the worker).
pub const FRAME_SALT: &[u8] = b"SocialHubCallFrameKey";
/// v2: AES-256 frame keys (5 Dec 2026). A client still on v1 derives other keys, so a call
/// between the two fails to connect instead of sending media the other side can't read.
const CALL_SALT: &[u8] = b"socialhub-call-v2";
/// Frame key length: AES-256 (the frame cryptors' 256-bit option; LiveKit `keySize: 256`).
pub const FRAME_KEY_LENGTH: usize = 32;

/// The security code alphabet: 64 emoji that look different at a glance, with names for
/// screen readers. Never reorder: both sides of a call must map the same bits to the same emoji.
pub const SAS_EMOJI: [(&str, &str); 64] = [
    ("🐶", "dog"),
    ("🐱", "cat"),
    ("🦁", "lion"),
    ("🐴", "horse"),
    ("🦄", "unicorn"),
    ("🐷", "pig"),
    ("🐘", "elephant"),
    ("🐰", "rabbit"),
    ("🐼", "panda"),
    ("🐓", "rooster"),
    ("🐧", "penguin"),
    ("🐢", "turtle"),
    ("🐟", "fish"),
    ("🐙", "octopus"),
    ("🦋", "butterfly"),
    ("🌷", "tulip"),
    ("🌳", "tree"),
    ("🌵", "cactus"),
    ("🍄", "mushroom"),
    ("🌏", "globe"),
    ("🌙", "moon"),
    ("☁️", "cloud"),
    ("🔥", "fire"),
    ("🍌", "banana"),
    ("🍎", "apple"),
    ("🍓", "strawberry"),
    ("🌽", "corn"),
    ("🍕", "pizza"),
    ("🎂", "cake"),
    ("❤️", "heart"),
    ("😀", "smiley"),
    ("🤖", "robot"),
    ("🎩", "hat"),
    ("👓", "glasses"),
    ("🔧", "wrench"),
    ("🎅", "santa"),
    ("👍", "thumbs up"),
    ("☂️", "umbrella"),
    ("⌛", "hourglass"),
    ("⏰", "clock"),
    ("🎁", "gift"),
    ("💡", "light bulb"),
    ("📕", "book"),
    ("✏️", "pencil"),
    ("📎", "paperclip"),
    ("✂️", "scissors"),
    ("🔒", "lock"),
    ("🔑", "key"),
    ("🔨", "hammer"),
    ("☎️", "telephone"),
    ("🏁", "flag"),
    ("🚂", "train"),
    ("🚲", "bicycle"),
    ("✈️", "aeroplane"),
    ("🚀", "rocket"),
    ("🏆", "trophy"),
    ("⚽", "ball"),
    ("🎸", "guitar"),
    ("🎺", "trumpet"),
    ("🔔", "bell"),
    ("⚓", "anchor"),
    ("🎧", "headphones"),
    ("📁", "folder"),
    ("📌", "pin"),
];

/// Length-prefixed concatenation so no two different inputs give the same bytes.
fn parts(items: &[&[u8]]) -> Vec<u8> {
    let mut out = vec![];
    for item in items {
        out.extend_from_slice(&(item.len() as u32).to_be_bytes());
        out.extend_from_slice(item);
    }
    out
}
fn expand(prk: &Hkdf<Sha256>, info: &[u8], out: &mut [u8]) -> Result<()> {
    prk.expand(info, out)
        .map_err(|_| anyhow::anyhow!("invalid_request"))
}

/// The call secret of one call in one chat epoch.
pub fn call_secret(
    archive_key: &[u8],
    conversation_id: &str,
    call_id: &str,
    epoch_id: &str,
) -> Result<Zeroizing<[u8; 32]>> {
    ensure!(archive_key.len() == 32, "invalid_key");
    let prk = Hkdf::<Sha256>::new(Some(CALL_SALT), archive_key);
    let mut out = Zeroizing::new([0; 32]);
    expand(
        &prk,
        &parts(&[
            conversation_id.as_bytes(),
            call_id.as_bytes(),
            epoch_id.as_bytes(),
        ]),
        out.as_mut(),
    )?;
    Ok(out)
}
fn sub_key(secret: &[u8; 32], label: &str, extra: &[&[u8]]) -> Result<Zeroizing<[u8; 32]>> {
    let prk = Hkdf::<Sha256>::from_prk(secret).map_err(|_| anyhow::anyhow!("invalid_key"))?;
    let mut items: Vec<&[u8]> = vec![label.as_bytes()];
    items.extend_from_slice(extra);
    let mut out = Zeroizing::new([0; 32]);
    expand(&prk, &parts(&items), out.as_mut())?;
    Ok(out)
}
/// The key that seals the call's signals (offer, answer, candidates, ringing…).
pub fn signal_key(secret: &[u8; 32]) -> Result<Zeroizing<[u8; 32]>> {
    sub_key(secret, "signal", &[])
}
/// The media key material of one participant (`account id:join id`).
pub fn media_material(secret: &[u8; 32], participant: &str) -> Result<Zeroizing<[u8; 32]>> {
    ensure!(
        !participant.is_empty() && participant.len() <= 128,
        "invalid_request"
    );
    sub_key(secret, "media", &[participant.as_bytes()])
}
/// The AES-256 frame key a frame cryptor derives from media material (HKDF-SHA256, the salt
/// above, 128 zero bytes of info, 32 bytes out), the same derivation as Apple's key provider in
/// HKDF mode with `keySize: 256` and the web's frame worker.
pub fn frame_key(material: &[u8]) -> Result<Zeroizing<[u8; FRAME_KEY_LENGTH]>> {
    ensure!(!material.is_empty(), "invalid_key");
    let prk = Hkdf::<Sha256>::new(Some(FRAME_SALT), material);
    let mut out = Zeroizing::new([0; FRAME_KEY_LENGTH]);
    expand(&prk, &[0; 128], out.as_mut())?;
    Ok(out)
}
/// Four indexes into [`SAS_EMOJI`] from the call secret and both sides' DTLS fingerprints
/// (sorted, so both sides compute the same code).
pub fn security_code(secret: &[u8; 32], fingerprints: &[String]) -> Result<[usize; 4]> {
    let mut sorted: Vec<String> = fingerprints
        .iter()
        .map(|f| f.trim().to_ascii_uppercase())
        .collect();
    sorted.sort();
    let refs: Vec<&[u8]> = sorted.iter().map(|f| f.as_bytes()).collect();
    let code = sub_key(secret, "sas", &refs)?;
    let bits = u32::from_be_bytes([code[0], code[1], code[2], 0]) >> 8;
    Ok([
        (bits >> 18 & 63) as usize,
        (bits >> 12 & 63) as usize,
        (bits >> 6 & 63) as usize,
        (bits & 63) as usize,
    ])
}

/// The IV for one frame: ssrc ‖ timestamp ‖ (timestamp − counter mod 0xFFFF).
pub fn frame_iv(ssrc: u32, timestamp: u32, counter: u32) -> [u8; IV_LENGTH] {
    let mut iv = [0; IV_LENGTH];
    iv[..4].copy_from_slice(&ssrc.to_be_bytes());
    iv[4..8].copy_from_slice(&timestamp.to_be_bytes());
    iv[8..].copy_from_slice(&timestamp.wrapping_sub(counter % 0xFFFF).to_be_bytes());
    iv
}
/// Encrypt one encoded frame, keeping `header` bytes in the clear (audio 1, VP8 key frame 10,
/// VP8 delta frame 3).
pub fn seal_frame(
    key: &[u8; FRAME_KEY_LENGTH],
    key_index: u8,
    header: usize,
    iv: [u8; IV_LENGTH],
    frame: &[u8],
) -> Result<Vec<u8>> {
    let header = header.min(frame.len());
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|_| anyhow::anyhow!("invalid_key"))?;
    let sealed = cipher
        .encrypt(
            Nonce::from_slice(&iv),
            Payload {
                msg: &frame[header..],
                aad: &frame[..header],
            },
        )
        .map_err(|_| anyhow::anyhow!("decryption_failed"))?;
    let mut out = Vec::with_capacity(frame.len() + 16 + IV_LENGTH + 2);
    out.extend_from_slice(&frame[..header]);
    out.extend_from_slice(&sealed);
    out.extend_from_slice(&iv);
    out.push(IV_LENGTH as u8);
    out.push(key_index);
    Ok(out)
}
/// A decrypted frame and the key index it named.
pub struct OpenedFrame {
    pub frame: Vec<u8>,
    pub key_index: u8,
}
/// Decrypt one frame of the format above; fails (`decryption_failed`) with any other key.
pub fn open_frame(key: &[u8; FRAME_KEY_LENGTH], header: usize, data: &[u8]) -> Result<OpenedFrame> {
    ensure!(
        data.len() >= header + 16 + IV_LENGTH + 2,
        "decryption_failed"
    );
    let key_index = data[data.len() - 1];
    ensure!(
        data[data.len() - 2] as usize == IV_LENGTH,
        "decryption_failed"
    );
    let iv_start = data.len() - 2 - IV_LENGTH;
    let iv = &data[iv_start..data.len() - 2];
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|_| anyhow::anyhow!("invalid_key"))?;
    let payload = cipher
        .decrypt(
            Nonce::from_slice(iv),
            Payload {
                msg: &data[header..iv_start],
                aad: &data[..header],
            },
        )
        .map_err(|_| anyhow::anyhow!("decryption_failed"))?;
    let mut frame = data[..header].to_vec();
    frame.extend_from_slice(&payload);
    Ok(OpenedFrame { frame, key_index })
}

fn key_bytes<const N: usize>(value: &Value, name: &str) -> Result<Zeroizing<[u8; N]>> {
    let data = Zeroizing::new(bytes(value, name)?);
    Ok(Zeroizing::new(
        data.as_slice()
            .try_into()
            .map_err(|_| anyhow::anyhow!("invalid_key"))?,
    ))
}
fn code_json(indexes: [usize; 4]) -> Value {
    let emoji: Vec<&str> = indexes.iter().map(|i| SAS_EMOJI[*i].0).collect();
    let names: Vec<&str> = indexes.iter().map(|i| SAS_EMOJI[*i].1).collect();
    json!({"emoji":emoji,"names":names,"indexes":indexes})
}

/// JSON operations (`socialhub_crypto::request`):
/// * `call_keys` `{key, conversation_id, call_id, epoch_id, participants?, fingerprints?}` →
///   `{signal_key, media: {participant: material}, code?}`
/// * `call_frame_seal` `{material, key_index, header, ssrc, timestamp, counter, frame}` → `{frame}`
/// * `call_frame_open` `{material, header, frame}` → `{frame, key_index}`
pub fn request(op: &str, value: &Value) -> Result<Value> {
    match op {
        "call_keys" => {
            let archive = key_bytes::<32>(value, "key")?;
            let secret = call_secret(
                archive.as_ref(),
                string(value, "conversation_id")?,
                string(value, "call_id")?,
                string(value, "epoch_id")?,
            )?;
            let mut media = serde_json::Map::new();
            if let Some(list) = value["participants"].as_array() {
                ensure!(list.len() <= 64, "invalid_request");
                for p in list {
                    let p = p.as_str().context("invalid_request")?;
                    media.insert(p.into(), json!(b64(media_material(&secret, p)?.as_ref())));
                }
            }
            let mut out = json!({"signal_key":b64(signal_key(&secret)?.as_ref()),"media":media});
            if let Some(list) = value["fingerprints"].as_array() {
                let prints: Vec<String> = list
                    .iter()
                    .filter_map(|f| f.as_str().map(str::to_owned))
                    .collect();
                ensure!(
                    prints.len() == list.len() && prints.len() <= 64,
                    "invalid_request"
                );
                out["code"] = code_json(security_code(&secret, &prints)?);
            }
            Ok(out)
        }
        "call_frame_seal" => {
            let key = frame_key(&bytes(value, "material")?)?;
            let n = |name: &str| value[name].as_u64().context("invalid_request");
            let iv = frame_iv(
                n("ssrc")? as u32,
                n("timestamp")? as u32,
                n("counter")? as u32,
            );
            let frame = seal_frame(
                &key,
                n("key_index")?.min(255) as u8,
                n("header")? as usize,
                iv,
                &bytes(value, "frame")?,
            )?;
            Ok(json!({"frame":b64(frame)}))
        }
        "call_frame_open" => {
            let key = frame_key(&bytes(value, "material")?)?;
            let header = value["header"].as_u64().context("invalid_request")? as usize;
            let opened = open_frame(&key, header, &bytes(value, "frame")?)?;
            Ok(json!({"frame":b64(opened.frame),"key_index":opened.key_index}))
        }
        _ => anyhow::bail!("unknown_operation"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ARCHIVE: [u8; 32] = [7; 32];

    #[test]
    fn keys_differ_per_call_epoch_and_participant() {
        let a = call_secret(&ARCHIVE, "chat", "call-1", "e1").unwrap();
        let b = call_secret(&ARCHIVE, "chat", "call-2", "e1").unwrap();
        let c = call_secret(&ARCHIVE, "chat", "call-1", "e2").unwrap();
        assert_ne!(*a, *b);
        assert_ne!(*a, *c);
        // Length prefixes: moving a character between fields changes the secret.
        assert_ne!(*call_secret(&ARCHIVE, "chatc", "all-1", "e1").unwrap(), *a);
        let alice = media_material(&a, "alice:1").unwrap();
        let bob = media_material(&a, "bob:1").unwrap();
        assert_ne!(*alice, *bob);
        assert_ne!(*signal_key(&a).unwrap(), *alice);
        assert_eq!(*media_material(&a, "alice:1").unwrap(), *alice);
    }

    #[test]
    fn frames_round_trip_and_fail_with_another_key() {
        let secret = call_secret(&ARCHIVE, "chat", "call", "e").unwrap();
        let key = frame_key(media_material(&secret, "alice:1").unwrap().as_ref()).unwrap();
        let other = frame_key(media_material(&secret, "bob:1").unwrap().as_ref()).unwrap();
        let frame: Vec<u8> = (0..200u8).collect();
        let sealed = seal_frame(&key, 3, 10, frame_iv(0xAABBCCDD, 90_000, 17), &frame).unwrap();
        assert_eq!(&sealed[..10], &frame[..10], "the codec header stays clear");
        assert_eq!(sealed.len(), frame.len() + 16 + 12 + 2);
        assert_eq!(sealed[sealed.len() - 2], 12);
        assert_eq!(sealed[sealed.len() - 1], 3);
        assert!(!sealed
            .windows(32)
            .any(|w| frame.windows(32).any(|f| f == w)));
        let opened = open_frame(&key, 10, &sealed).unwrap();
        assert_eq!(opened.frame, frame);
        assert_eq!(opened.key_index, 3);
        assert!(open_frame(&other, 10, &sealed).is_err());
        // The clear header is authenticated.
        let mut tampered = sealed.clone();
        tampered[0] ^= 1;
        assert!(open_frame(&key, 10, &tampered).is_err());
    }

    #[test]
    fn frame_keys_are_aes_256_and_old_aes_128_frames_do_not_open() {
        use aes_gcm::Aes128Gcm;
        let secret = call_secret(&ARCHIVE, "chat", "call", "e").unwrap();
        let material = media_material(&secret, "alice:1").unwrap();
        let key = frame_key(material.as_ref()).unwrap();
        assert_eq!(key.len(), 32);
        // The first 16 bytes are what a v1 (AES-128) cryptor derived: HKDF output is a prefix.
        let old = Aes128Gcm::new_from_slice(&key[..16]).unwrap();
        let iv = frame_iv(1, 960, 1);
        let mut frame = vec![0x80];
        frame.extend(
            old.encrypt(
                Nonce::from_slice(&iv),
                Payload {
                    msg: &[9u8; 40],
                    aad: &[0x80],
                },
            )
            .unwrap(),
        );
        frame.extend_from_slice(&iv);
        frame.extend_from_slice(&[12, 0]);
        assert!(open_frame(&key, 1, &frame).is_err());
        // And v1 call secrets differ, so signals between v1 and v2 clients fail too.
        let prk = Hkdf::<Sha256>::new(Some(b"socialhub-call-v1".as_slice()), &ARCHIVE);
        let mut v1 = [0u8; 32];
        prk.expand(&parts(&[b"chat", b"call", b"e"]), &mut v1)
            .unwrap();
        assert_ne!(v1, *secret);
    }

    #[test]
    fn iv_matches_the_cryptor_layout() {
        let iv = frame_iv(1, 1000, 5);
        assert_eq!(iv, [0, 0, 0, 1, 0, 0, 3, 232, 0, 0, 3, 227]);
        // The counter wraps modulo 0xFFFF, the timestamp subtraction wraps around u32.
        assert_eq!(
            &frame_iv(1, 2, 0xFFFF + 5)[8..],
            &(2u32.wrapping_sub(5)).to_be_bytes()
        );
    }

    #[test]
    fn security_code_is_symmetric_and_bound_to_keys() {
        let s = call_secret(&ARCHIVE, "chat", "call", "e").unwrap();
        let fp = ["AA:BB".to_owned(), "cc:dd".to_owned()];
        let rev = [fp[1].clone(), fp[0].clone()];
        assert_eq!(
            security_code(&s, &fp).unwrap(),
            security_code(&s, &rev).unwrap()
        );
        let other = call_secret(&[8; 32], "chat", "call", "e").unwrap();
        assert_ne!(
            security_code(&s, &fp).unwrap(),
            security_code(&other, &fp).unwrap()
        );
        assert_ne!(
            security_code(&s, &fp).unwrap(),
            security_code(&s, &["AA:BB".into(), "CC:DE".into()]).unwrap()
        );
        let unique: std::collections::BTreeSet<_> = SAS_EMOJI.iter().map(|e| e.0).collect();
        assert_eq!(unique.len(), 64);
    }

    #[test]
    fn json_ops_round_trip() {
        let keys = request(
            "call_keys",
            &json!({"key":b64(ARCHIVE),"conversation_id":"c","call_id":"k","epoch_id":"e","participants":["a:1"],"fingerprints":["x","y"]}),
        )
        .unwrap();
        let material = keys["media"]["a:1"].clone();
        assert_eq!(keys["code"]["emoji"].as_array().unwrap().len(), 4);
        let sealed = request(
            "call_frame_seal",
            &json!({"material":material,"key_index":0,"header":1,"ssrc":5,"timestamp":960,"counter":1,"frame":b64([9u8;40])}),
        )
        .unwrap();
        let opened = request(
            "call_frame_open",
            &json!({"material":material,"header":1,"frame":sealed["frame"]}),
        )
        .unwrap();
        assert_eq!(opened["frame"], json!(b64([9u8; 40])));
    }
}
