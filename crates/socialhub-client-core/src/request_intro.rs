//! The private name and picture a message request carries (docs/specs/message-requests.md
//! "Private name and picture"; owner, 1 Jan 2027).
//!
//! A snapshot, not the profile key: the sender's device copies the private name and a small
//! version of the private picture, signs them, and seals them to the recipient's receiving key.
//! So the recipient sees who is asking, but nothing that changes later and nothing else from the
//! private profile. Every snapshot has the same size ([`PLAIN`]), with or without a name or a
//! picture, so the server learns neither.
//!
//! Plaintext: a 4-byte big-endian header length, the header
//! `{"v":1,"name","picture_bytes","signature"}`, the JPEG, and zeros up to [`PLAIN`].
use crate::{
    crypto, decoded, encoded, peer_cards::card_private_name, purpose, text, Client, Transport,
};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

/// Size of every snapshot before sealing.
pub const PLAIN: usize = 128 * 1024;
/// Largest picture inside it; the rest is room for the header.
const PICTURE_MAX: usize = PLAIN - 4096;
/// Longest edge of the picture.
const EDGE: u32 = 640;

fn context(request_id: &str, sender: &Value, recipient: &Value) -> Value {
    purpose(
        "message-request-intro",
        json!({"v":1,"request_id":request_id,"sender_id":sender,"recipient_id":recipient}),
    )
}
/// What the sender signs: these values, for this request, to this person.
fn statement(ctx: &Value, name: &Value, picture: &[u8]) -> Value {
    json!({"context":ctx,"name":name,"picture_sha256":format!("{:x}", Sha256::digest(picture))})
}

/// A fresh JPEG of at most [`EDGE`] pixels that fits: nothing but pixels is copied, so no
/// metadata of the original travels along.
pub(crate) fn small_picture(original: &[u8]) -> Result<Vec<u8>> {
    let img = image::load_from_memory(original).context("invalid_image")?;
    for (edge, quality) in [(EDGE, 82), (EDGE, 65), (480, 65), (320, 50)] {
        let scaled = if img.width().max(img.height()) > edge {
            img.thumbnail(edge, edge)
        } else {
            img.clone()
        }
        .to_rgb8();
        let mut out = vec![];
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, quality)
            .encode_image(&scaled)?;
        if out.len() <= PICTURE_MAX {
            return Ok(out);
        }
    }
    anyhow::bail!("invalid_image")
}

fn pack(header: &Value, picture: &[u8]) -> Result<Vec<u8>> {
    let header = serde_json::to_vec(header)?;
    ensure!(
        4 + header.len() + picture.len() <= PLAIN,
        "message_request_intro_too_large"
    );
    let mut out = Vec::with_capacity(PLAIN);
    out.extend_from_slice(&(header.len() as u32).to_be_bytes());
    out.extend_from_slice(&header);
    out.extend_from_slice(picture);
    out.resize(PLAIN, 0);
    Ok(out)
}
fn unpack(plain: &[u8]) -> Result<(Value, Vec<u8>)> {
    let bad = "invalid_message_request_intro";
    ensure!(plain.len() == PLAIN, bad);
    let size = u32::from_be_bytes(plain[..4].try_into()?) as usize;
    let header: Value =
        serde_json::from_slice(plain[4..].get(..size).context(bad)?).context(bad)?;
    ensure!(header["v"] == 1, bad);
    let length = header["picture_bytes"].as_u64().context(bad)? as usize;
    ensure!(length <= PICTURE_MAX, bad);
    let picture = plain[4 + size..].get(..length).context(bad)?.to_vec();
    Ok((header, picture))
}
/// A JPEG of sensible size that really decodes, so a prepared file never reaches the apps.
fn checked_picture(picture: &[u8]) -> Result<()> {
    let bad = "invalid_message_request_intro";
    let mut reader =
        image::ImageReader::with_format(std::io::Cursor::new(picture), image::ImageFormat::Jpeg);
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(EDGE);
    limits.max_image_height = Some(EDGE);
    reader.limits(limits);
    reader.decode().context(bad)?;
    Ok(())
}

/// Check an opened snapshot against the sender's signing key: `{"name","picture"}`, the picture
/// as base64 JPEG; either is null when the sender has none.
fn verified(plain: &[u8], ctx: &Value, signing_key: &Value) -> Result<Value> {
    let (header, picture) = unpack(plain)?;
    crypto(
        json!({"public_key":signing_key,"message":statement(ctx, &header["name"], &picture),
               "signature":header["signature"]}),
        "verify",
    )
    .context("invalid_message_request_intro")?;
    if !picture.is_empty() {
        checked_picture(&picture)?;
    }
    Ok(json!({
        "name": card_private_name(&header["name"]),
        "picture": (!picture.is_empty()).then(|| encoded(&picture)),
    }))
}

impl<T: Transport> Client<T> {
    /// The own private name and picture as they would be sent now.
    fn own_request_intro(&mut self) -> Result<(Value, Vec<u8>)> {
        self.sync_private_profile(false)?;
        let name = json!(self.own_private_name());
        let status = self.profile_image_status("me")?;
        // A newer picture whose keys are not here yet: try again rather than send an old face.
        ensure!(status["pending"] != true, "private_picture_pending");
        let picture = if status["private"] == true {
            small_picture(&self.profile_image("me", "private", "medium")?)?
        } else {
            vec![]
        };
        Ok((name, picture))
    }
    /// The sealed snapshot for a new request to `peer`.
    pub(crate) fn seal_request_intro(&mut self, request_id: &str, peer: &Value) -> Result<Value> {
        let (name, picture) = self.own_request_intro()?;
        let ctx = context(request_id, &self.account["id"], &peer["id"]);
        let signature = self.sign(&statement(&ctx, &name, &picture), false)?;
        let plain = pack(
            &json!({"v":1,"name":name,"picture_bytes":picture.len(),"signature":signature}),
            &picture,
        )?;
        self.wrap_for(peer, &json!(encoded(plain)), &ctx)
    }
    /// The private name and picture that came with an incoming request (see [`verified`]);
    /// null when it has none.
    pub fn message_request_intro(&mut self, request_id: &str) -> Result<Value> {
        let row = self.get(&format!("/message-requests/{request_id}/intro"))?;
        if row["intro"].is_null() {
            return Ok(Value::Null);
        }
        text(&row["sender"]["id"])?;
        let ctx = context(request_id, &row["sender"]["id"], &self.account["id"]);
        let plain = decoded(&self.open_grant(&row["intro"], &ctx)?)?;
        verified(&plain, &ctx, &row["sender"]["signing_public_key"])
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn photo(w: u32, h: u32) -> Vec<u8> {
        drawn(w, h, |x, y| [(x * 255 / w) as u8, (y * 255 / h) as u8, 90])
    }
    fn drawn(w: u32, h: u32, pixel: impl Fn(u32, u32) -> [u8; 3]) -> Vec<u8> {
        let mut out = std::io::Cursor::new(vec![]);
        image::RgbImage::from_fn(w, h, |x, y| image::Rgb(pixel(x, y)))
            .write_to(&mut out, image::ImageFormat::Png)
            .unwrap();
        out.into_inner()
    }
    fn sealed_plain(key: &Value, ctx: &Value, name: Value, picture: &[u8]) -> Vec<u8> {
        let signature = crypto(
            json!({"private_key":key["private_key"],"message":statement(ctx, &name, picture)}),
            "sign",
        )
        .unwrap()["signature"]
            .clone();
        pack(
            &json!({"v":1,"name":name,"picture_bytes":picture.len(),"signature":signature}),
            picture,
        )
        .unwrap()
    }

    #[test]
    fn every_snapshot_has_one_size_and_opens_to_name_and_picture() {
        let key = crypto(json!({}), "signing_keypair").unwrap();
        let ctx = context("r1", &json!("a"), &json!("b"));
        let picture = small_picture(&photo(2000, 1500)).unwrap();
        let both = sealed_plain(&key, &ctx, json!("Marco"), &picture);
        let none = sealed_plain(&key, &ctx, Value::Null, &[]);
        assert_eq!((both.len(), none.len()), (PLAIN, PLAIN));
        let opened = verified(&both, &ctx, &key["public_key"]).unwrap();
        assert_eq!(opened["name"], "Marco");
        let back = image::load_from_memory(&decoded(&opened["picture"]).unwrap()).unwrap();
        assert_eq!(back.width().max(back.height()), EDGE);
        // Noise, which hardly compresses, is made smaller until it fits.
        let noise = small_picture(&drawn(2000, 1500, |x, y| {
            [
                (x * 31 % 251) as u8,
                (y * 17 % 241) as u8,
                (x * y % 199) as u8,
            ]
        }))
        .unwrap();
        assert!(noise.len() <= PICTURE_MAX);
        let opened = verified(&none, &ctx, &key["public_key"]).unwrap();
        assert_eq!(opened, json!({"name":null,"picture":null}));
    }

    #[test]
    fn a_changed_snapshot_another_request_or_another_sender_is_refused() {
        let key = crypto(json!({}), "signing_keypair").unwrap();
        let other = crypto(json!({}), "signing_keypair").unwrap();
        let ctx = context("r1", &json!("a"), &json!("b"));
        let picture = small_picture(&photo(300, 300)).unwrap();
        let plain = sealed_plain(&key, &ctx, json!("Marco"), &picture);
        assert!(verified(&plain, &ctx, &other["public_key"]).is_err());
        let elsewhere = context("r2", &json!("a"), &json!("b"));
        assert!(verified(&plain, &elsewhere, &key["public_key"]).is_err());
        let mut swapped = plain.clone();
        let size = u32::from_be_bytes(plain[..4].try_into().unwrap()) as usize;
        swapped[4 + size + 200] ^= 1;
        assert!(verified(&swapped, &ctx, &key["public_key"]).is_err());
        assert!(verified(&plain[..1000], &ctx, &key["public_key"]).is_err());
        // Signed, but not a picture: refused too.
        let junk = sealed_plain(&key, &ctx, json!("Marco"), b"<svg onload=alert(1)>");
        assert!(verified(&junk, &ctx, &key["public_key"]).is_err());
    }
}
