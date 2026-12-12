//! Metadata of photos and videos (owner decision, 30 Nov 2026; docs/specs/posting.md "Media
//! metadata").
//!
//! Every photo and video leaves the device without metadata: no location, camera, dates, editing
//! software, colour profile, comments or embedded thumbnails. The one field written is the AI
//! marker for media that the public-post check found to be AI-generated: IPTC Digital Source Type
//! in an XMP packet (`Iptc4xmpExt:DigitalSourceType` =
//! `http://cv.iptc.org/newscodes/digitalsourcetype/trainedAlgorithmicMedia`). Other media get no
//! field at all (never "digitalCapture": nothing here proves a camera took it). No C2PA.
//!
//! [`clean`] rebuilds the container without touching the picture or sound data:
//! - JPEG: keeps the image segments, a thumbnail-free JFIF header and an Adobe colour-transform
//!   segment; drops every other APPn (EXIF, XMP, ICC, MPF, maker notes) and comments.
//! - PNG: keeps the image chunks, transparency, gamma/chromaticity/sRGB and the APNG animation
//!   chunks; drops text, EXIF, time, ICC, physical size and anything unknown.
//! - WebP: keeps VP8X (its EXIF/XMP/ICC flags cleared), ANIM/ANMF, ALPH, VP8, VP8L; drops ICCP,
//!   EXIF, XMP and anything unknown. Writing the marker turns a simple WebP into an extended one.
//! - GIF: drops comments and application extensions other than the looping ones (XMP, ICC).
//!   GIFs never carry the marker (post photos are never GIFs).
//! - MP4/MOV: works in place, so no sample offset moves: `udta`, `meta`, `uuid` and free space
//!   become zero-filled `free` boxes, creation and modification times in `mvhd`/`tkhd`/`mdhd` are
//!   zeroed, handler names are blanked, and tracks other than video and sound (timed location,
//!   camera data, timecode) are removed with their samples zeroed. The marker is an XMP `uuid`
//!   box appended at the end of the file.
//!
//! HEIC/AVIF and WebM are refused (`unsupported_media_type`); the apps convert them first.
//!
//! Files sent in chats (any type) go through [`clean_file`] instead (module [`files`]): the same
//! cleaning for photos and videos, plus HEIC/AVIF, PDF, Office and OpenDocument files, MP3, FLAC,
//! Ogg, WAV and WebM; anything it can't clean safely is sent unchanged.
use std::fmt;

pub mod files;
#[cfg(all(feature = "provenance", not(target_os = "watchos")))]
pub mod provenance;
pub use files::{clean_file, Cleaned};

/// IPTC Digital Source Type for media made by a trained model (the AI marker's only value).
pub const AI_SOURCE_TYPE: &str =
    "http://cv.iptc.org/newscodes/digitalsourcetype/trainedAlgorithmicMedia";
const JPEG_XMP: &[u8] = b"http://ns.adobe.com/xap/1.0/\0";
const PNG_XMP: &[u8] = b"XML:com.adobe.xmp";
/// The XMP `uuid` box of ISO base media files.
const MP4_XMP: [u8; 16] = [
    0xBE, 0x7A, 0xCF, 0xCB, 0x97, 0xA9, 0x42, 0xE8, 0x9C, 0x71, 0x99, 0x94, 0x91, 0xE3, 0xAF, 0xAC,
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MetaError(pub &'static str);
impl fmt::Display for MetaError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.0)
    }
}
impl std::error::Error for MetaError {}
pub type Result<T> = std::result::Result<T, MetaError>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Jpeg,
    Png,
    Webp,
    Gif,
    Mp4,
}

/// The container by its first bytes (`None`: not one this crate rewrites).
pub fn kind(b: &[u8]) -> Option<Kind> {
    if b.starts_with(&[0xFF, 0xD8, 0xFF]) {
        Some(Kind::Jpeg)
    } else if b.starts_with(b"\x89PNG\r\n\x1a\n") {
        Some(Kind::Png)
    } else if b.len() >= 12 && &b[..4] == b"RIFF" && &b[8..12] == b"WEBP" {
        Some(Kind::Webp)
    } else if b.starts_with(b"GIF87a") || b.starts_with(b"GIF89a") {
        Some(Kind::Gif)
    } else if b.len() >= 12
        && &b[4..8] == b"ftyp"
        && ![
            &b"heic"[..],
            b"heix",
            b"hevc",
            b"heim",
            b"heis",
            b"mif1",
            b"msf1",
            b"avif",
            b"avis",
        ]
        .contains(&&b[8..12])
    {
        Some(Kind::Mp4)
    } else {
        None
    }
}

/// The XMP packet of the AI marker: the Digital Source Type and nothing else.
pub fn ai_xmp() -> String {
    format!(
        "<?xpacket begin=\"\u{feff}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\
<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\
<rdf:Description rdf:about=\"\" xmlns:Iptc4xmpExt=\"http://iptc.org/std/Iptc4xmpExt/2008-02-29/\" \
Iptc4xmpExt:DigitalSourceType=\"{AI_SOURCE_TYPE}\"/></rdf:RDF></x:xmpmeta><?xpacket end=\"r\"?>"
    )
}

/// `bytes` without metadata; with `ai`, carrying the AI marker (not for GIF).
pub fn clean(bytes: &[u8], ai: bool) -> Result<Vec<u8>> {
    match kind(bytes) {
        Some(Kind::Jpeg) => jpeg(bytes, ai),
        Some(Kind::Png) => png(bytes, ai),
        Some(Kind::Webp) => webp(bytes, ai),
        Some(Kind::Gif) => gif(bytes),
        Some(Kind::Mp4) => mp4(bytes, ai),
        None => Err(MetaError("unsupported_media_type")),
    }
}

/// Every XMP packet in the file (JPEG APP1, PNG iTXt, WebP `XMP `, MP4 `uuid`).
pub fn xmp_packets(b: &[u8]) -> Vec<String> {
    let raw: Vec<&[u8]> = match kind(b) {
        Some(Kind::Jpeg) => jpeg_segments(b)
            .into_iter()
            .filter(|(m, d)| *m == 0xE1 && d.starts_with(JPEG_XMP))
            .map(|(_, d)| &d[JPEG_XMP.len()..])
            .collect(),
        Some(Kind::Png) => png_chunks(b)
            .unwrap_or_default()
            .into_iter()
            .filter(|(t, d)| {
                t == b"iTXt" && d.starts_with(PNG_XMP) && d.get(PNG_XMP.len()) == Some(&0)
            })
            .filter_map(|(_, d)| itxt_text(d))
            .collect(),
        Some(Kind::Webp) => riff_chunks(b)
            .unwrap_or_default()
            .into_iter()
            .filter(|(t, _)| t == b"XMP ")
            .map(|(_, d)| d)
            .collect(),
        Some(Kind::Mp4) => boxes(b, 0, b.len())
            .unwrap_or_default()
            .into_iter()
            .filter(|x| &x.kind == b"uuid" && b[x.body..x.end].starts_with(&MP4_XMP))
            .map(|x| &b[x.body + 16..x.end])
            .collect(),
        _ => vec![],
    };
    raw.into_iter()
        .map(|d| String::from_utf8_lossy(d).into_owned())
        .collect()
}

/// The IPTC Digital Source Type the file declares, if any.
pub fn digital_source_type(b: &[u8]) -> Option<String> {
    xmp_packets(b).iter().find_map(|p| source_type_in(p))
}

/// Whether the file carries the AI marker.
pub fn declares_ai(b: &[u8]) -> bool {
    digital_source_type(b).as_deref() == Some(AI_SOURCE_TYPE)
}

/// `DigitalSourceType` as an attribute (`="…"`), `rdf:resource` or element text.
fn source_type_in(packet: &str) -> Option<String> {
    let at = packet.find("DigitalSourceType")? + "DigitalSourceType".len();
    let rest = packet[at..].trim_start();
    let quoted = |s: &str| -> Option<String> {
        let s = s.trim_start().strip_prefix('=')?.trim_start();
        let quote = s.chars().next().filter(|c| *c == '"' || *c == '\'')?;
        let s = &s[1..];
        Some(s[..s.find(quote)?].trim().to_owned())
    };
    if rest.starts_with('=') {
        return quoted(rest);
    }
    if let Some(r) = rest.strip_prefix("rdf:resource") {
        return quoted(r);
    }
    let text = rest.strip_prefix('>')?;
    Some(text[..text.find('<')?].trim().to_owned()).filter(|s| !s.is_empty())
}

// ---- JPEG ---------------------------------------------------------------------------------

/// Segments before the first scan: `(marker, data without the length)`.
fn jpeg_segments(b: &[u8]) -> Vec<(u8, &[u8])> {
    let mut out = vec![];
    let mut pos = 2;
    while pos + 4 <= b.len() && b[pos] == 0xFF {
        let marker = b[pos + 1];
        if marker == 0xFF {
            pos += 1;
            continue;
        }
        if marker == 0xDA || marker == 0xD9 {
            break;
        }
        if marker == 0x01 || (0xD0..=0xD7).contains(&marker) {
            pos += 2;
            continue;
        }
        let len = u16::from_be_bytes([b[pos + 2], b[pos + 3]]) as usize;
        if len < 2 || pos + 2 + len > b.len() {
            break;
        }
        out.push((marker, &b[pos + 4..pos + 2 + len]));
        pos += 2 + len;
    }
    out
}

fn jpeg(b: &[u8], ai: bool) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_jpeg");
    let mut out = Vec::with_capacity(b.len() + 512);
    out.extend_from_slice(&[0xFF, 0xD8]);
    let mut pos = 2;
    loop {
        if pos + 2 > b.len() || b[pos] != 0xFF {
            return Err(BAD);
        }
        let marker = b[pos + 1];
        if marker == 0xFF {
            pos += 1;
            continue;
        }
        if marker == 0xD9 {
            out.extend_from_slice(&[0xFF, 0xD9]);
            if ai {
                // Right after the JFIF header when there is one, else right after SOI.
                let at = if out[2..4] == [0xFF, 0xE0] {
                    4 + u16::from_be_bytes([out[4], out[5]]) as usize
                } else {
                    2
                };
                let packet = ai_xmp();
                let size = 2 + JPEG_XMP.len() + packet.len();
                let mut app1 = vec![0xFF, 0xE1];
                app1.extend_from_slice(&(size as u16).to_be_bytes());
                app1.extend_from_slice(JPEG_XMP);
                app1.extend_from_slice(packet.as_bytes());
                out.splice(at..at, app1);
            }
            return Ok(out);
        }
        if marker == 0x01 || (0xD0..=0xD7).contains(&marker) {
            out.extend_from_slice(&b[pos..pos + 2]);
            pos += 2;
            continue;
        }
        if pos + 4 > b.len() {
            return Err(BAD);
        }
        let len = u16::from_be_bytes([b[pos + 2], b[pos + 3]]) as usize;
        let end = pos + 2 + len;
        if len < 2 || end > b.len() {
            return Err(BAD);
        }
        let data = &b[pos + 4..end];
        match marker {
            // JFIF without its thumbnail (JFXX extensions are thumbnails too).
            0xE0 if data.starts_with(b"JFIF\0") && data.len() >= 14 => {
                out.extend_from_slice(&[0xFF, 0xE0, 0x00, 0x10]);
                out.extend_from_slice(&data[..12]);
                out.extend_from_slice(&[0, 0]);
            }
            // Adobe's colour transform changes how the picture decodes.
            0xEE if data.starts_with(b"Adobe") => out.extend_from_slice(&b[pos..end]),
            0xE0..=0xEF | 0xFE => {}
            0xDA => {
                out.extend_from_slice(&b[pos..end]);
                // Entropy-coded data up to the next marker that is not a restart or stuffing.
                let mut i = end;
                while i + 1 < b.len() {
                    if b[i] == 0xFF
                        && b[i + 1] != 0
                        && !(0xD0..=0xD7).contains(&b[i + 1])
                        && b[i + 1] != 0xFF
                    {
                        break;
                    }
                    i += 1;
                }
                if i + 1 >= b.len() {
                    return Err(BAD);
                }
                out.extend_from_slice(&b[end..i]);
                pos = i;
                continue;
            }
            _ => out.extend_from_slice(&b[pos..end]),
        }
        pos = end;
    }
}

// ---- PNG ----------------------------------------------------------------------------------

fn crc32(parts: &[&[u8]]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for part in parts {
        for &byte in *part {
            crc ^= byte as u32;
            for _ in 0..8 {
                crc = if crc & 1 != 0 {
                    (crc >> 1) ^ 0xEDB8_8320
                } else {
                    crc >> 1
                };
            }
        }
    }
    !crc
}

fn png_chunks(b: &[u8]) -> Result<Vec<([u8; 4], &[u8])>> {
    const BAD: MetaError = MetaError("invalid_png");
    let mut out = vec![];
    let mut pos = 8;
    loop {
        if pos + 12 > b.len() {
            return Err(BAD);
        }
        let len = u32::from_be_bytes(b[pos..pos + 4].try_into().unwrap()) as usize;
        let kind: [u8; 4] = b[pos + 4..pos + 8].try_into().unwrap();
        let end = pos.checked_add(12 + len).ok_or(BAD)?;
        if end > b.len() {
            return Err(BAD);
        }
        out.push((kind, &b[pos + 8..pos + 8 + len]));
        pos = end;
        if &kind == b"IEND" {
            return Ok(out);
        }
    }
}

/// The text of an uncompressed iTXt chunk.
fn itxt_text(d: &[u8]) -> Option<&[u8]> {
    let mut rest = &d[d.iter().position(|&c| c == 0)? + 1..];
    if rest.len() < 2 || rest[0] != 0 {
        return None;
    }
    rest = &rest[2..];
    rest = &rest[rest.iter().position(|&c| c == 0)? + 1..];
    Some(&rest[rest.iter().position(|&c| c == 0)? + 1..])
}

fn png(b: &[u8], ai: bool) -> Result<Vec<u8>> {
    const KEEP: [&[u8; 4]; 10] = [
        b"IHDR", b"PLTE", b"IDAT", b"IEND", b"tRNS", b"gAMA", b"cHRM", b"sRGB", b"acTL", b"fcTL",
    ];
    let chunks = png_chunks(b)?;
    let mut out = Vec::with_capacity(b.len() + 512);
    out.extend_from_slice(&b[..8]);
    let write = |out: &mut Vec<u8>, kind: &[u8; 4], data: &[u8]| {
        out.extend_from_slice(&(data.len() as u32).to_be_bytes());
        out.extend_from_slice(kind);
        out.extend_from_slice(data);
        out.extend_from_slice(&crc32(&[kind, data]).to_be_bytes());
    };
    for (kind, data) in chunks {
        if KEEP.contains(&&kind) || &kind == b"fdAT" {
            write(&mut out, &kind, data);
        }
        if ai && &kind == b"IHDR" {
            let mut text = PNG_XMP.to_vec();
            text.extend_from_slice(&[0, 0, 0, 0, 0]);
            text.extend_from_slice(ai_xmp().as_bytes());
            write(&mut out, b"iTXt", &text);
        }
    }
    Ok(out)
}

// ---- WebP ---------------------------------------------------------------------------------

fn riff_chunks(b: &[u8]) -> Result<Vec<([u8; 4], &[u8])>> {
    const BAD: MetaError = MetaError("invalid_webp");
    let declared = u32::from_le_bytes(b[4..8].try_into().unwrap()) as usize;
    let end = (declared + 8).min(b.len());
    let mut out = vec![];
    let mut pos = 12;
    while pos + 8 <= end {
        let kind: [u8; 4] = b[pos..pos + 4].try_into().unwrap();
        let len = u32::from_le_bytes(b[pos + 4..pos + 8].try_into().unwrap()) as usize;
        let data_end = (pos + 8).checked_add(len).ok_or(BAD)?;
        if data_end > end {
            return Err(BAD);
        }
        out.push((kind, &b[pos + 8..data_end]));
        pos = data_end + (len & 1);
    }
    if out.is_empty() {
        return Err(BAD);
    }
    Ok(out)
}

/// Canvas size and alpha of a simple (VP8 or VP8L) WebP, for the VP8X header the marker needs.
fn webp_canvas(chunks: &[([u8; 4], &[u8])]) -> Result<(u32, u32, bool)> {
    const BAD: MetaError = MetaError("invalid_webp");
    for (kind, d) in chunks {
        if kind == b"VP8 " && d.len() >= 10 && d[3..6] == [0x9D, 0x01, 0x2A] {
            let w = u16::from_le_bytes([d[6], d[7]]) as u32 & 0x3FFF;
            let h = u16::from_le_bytes([d[8], d[9]]) as u32 & 0x3FFF;
            return Ok((w, h, false));
        }
        if kind == b"VP8L" && d.len() >= 5 && d[0] == 0x2F {
            let bits = u32::from_le_bytes([d[1], d[2], d[3], d[4]]);
            return Ok((
                (bits & 0x3FFF) + 1,
                ((bits >> 14) & 0x3FFF) + 1,
                bits >> 28 & 1 == 1,
            ));
        }
    }
    Err(BAD)
}

fn webp(b: &[u8], ai: bool) -> Result<Vec<u8>> {
    let chunks = riff_chunks(b)?;
    let mut body: Vec<u8> = b"WEBP".to_vec();
    let push = |body: &mut Vec<u8>, kind: &[u8], data: &[u8]| {
        body.extend_from_slice(kind);
        body.extend_from_slice(&(data.len() as u32).to_le_bytes());
        body.extend_from_slice(data);
        if data.len() & 1 == 1 {
            body.push(0);
        }
    };
    let has_vp8x = chunks.iter().any(|(k, _)| k == b"VP8X");
    if ai && !has_vp8x {
        let (w, h, alpha) = webp_canvas(&chunks)?;
        let mut x = vec![0u8; 10];
        x[0] = 0x04 | if alpha { 0x10 } else { 0 };
        x[4..7].copy_from_slice(&(w - 1).to_le_bytes()[..3]);
        x[7..10].copy_from_slice(&(h - 1).to_le_bytes()[..3]);
        push(&mut body, b"VP8X", &x);
    }
    for (kind, data) in &chunks {
        match kind {
            b"VP8X" if data.len() >= 10 => {
                let mut x = data.to_vec();
                // ICC (0x20), EXIF (0x08) and XMP (0x04) flags.
                x[0] = (x[0] & !0x2C) | if ai { 0x04 } else { 0 };
                push(&mut body, b"VP8X", &x);
            }
            b"ANIM" | b"ANMF" | b"ALPH" | b"VP8 " | b"VP8L" => push(&mut body, kind, data),
            _ => {}
        }
    }
    if ai {
        push(&mut body, b"XMP ", ai_xmp().as_bytes());
    }
    let mut out = b"RIFF".to_vec();
    out.extend_from_slice(&(body.len() as u32).to_le_bytes());
    out.extend_from_slice(&body);
    Ok(out)
}

// ---- GIF ----------------------------------------------------------------------------------

fn gif(b: &[u8]) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_gif");
    if b.len() < 13 {
        return Err(BAD);
    }
    let table = |packed: u8| {
        if packed & 0x80 != 0 {
            3 << ((packed & 7) + 1)
        } else {
            0
        }
    };
    // Sub-blocks from `pos` through the terminator: the end offset.
    let blocks = |mut pos: usize| -> Result<usize> {
        loop {
            let n = *b.get(pos).ok_or(BAD)? as usize;
            pos += 1 + n;
            if n == 0 {
                return Ok(pos);
            }
        }
    };
    let mut pos = 13 + table(b[10]);
    if pos > b.len() {
        return Err(BAD);
    }
    let mut out = b[..pos].to_vec();
    loop {
        match *b.get(pos).ok_or(BAD)? {
            0x3B => {
                out.push(0x3B);
                return Ok(out);
            }
            0x2C => {
                let head = pos + 10;
                let packed = *b.get(pos + 9).ok_or(BAD)?;
                let data = head + table(packed);
                let end = blocks(data + 1)?;
                out.extend_from_slice(b.get(pos..end).ok_or(BAD)?);
                pos = end;
            }
            0x21 => {
                let label = *b.get(pos + 1).ok_or(BAD)?;
                let end = blocks(pos + 2)?;
                let keep = match label {
                    0xFE => false,
                    0xFF => {
                        let id = b.get(pos + 3..pos + 14).ok_or(BAD)?;
                        b.get(pos + 2) == Some(&11)
                            && (id == b"NETSCAPE2.0" || id == b"ANIMEXTS1.0")
                    }
                    _ => true,
                };
                if keep {
                    out.extend_from_slice(b.get(pos..end).ok_or(BAD)?);
                }
                pos = end;
            }
            _ => return Err(BAD),
        }
    }
}

// ---- MP4 / MOV ----------------------------------------------------------------------------

struct Mp4Box {
    kind: [u8; 4],
    start: usize,
    /// First byte after the header.
    body: usize,
    end: usize,
}

fn boxes(b: &[u8], from: usize, to: usize) -> Result<Vec<Mp4Box>> {
    const BAD: MetaError = MetaError("invalid_mp4");
    let mut out = vec![];
    let mut pos = from;
    while pos + 8 <= to {
        let size32 = u32::from_be_bytes(b[pos..pos + 4].try_into().unwrap()) as u64;
        let kind: [u8; 4] = b[pos + 4..pos + 8].try_into().unwrap();
        let (size, header) = match size32 {
            0 => ((to - pos) as u64, 8),
            1 => {
                let large = b.get(pos + 8..pos + 16).ok_or(BAD)?;
                (u64::from_be_bytes(large.try_into().unwrap()), 16)
            }
            n => (n, 8),
        };
        if size < header as u64 || pos as u64 + size > to as u64 {
            return Err(BAD);
        }
        let end = pos + size as usize;
        out.push(Mp4Box {
            kind,
            start: pos,
            body: pos + header,
            end,
        });
        pos = end;
    }
    Ok(out)
}

/// A zero-filled `free` box in place of `x`.
fn blank(b: &mut [u8], x: &Mp4Box) {
    b[x.start + 4..x.start + 8].copy_from_slice(b"free");
    b[x.body..x.end].fill(0);
}

fn be32(b: &[u8], at: usize) -> Option<u32> {
    Some(u32::from_be_bytes(b.get(at..at + 4)?.try_into().ok()?))
}
fn be64(b: &[u8], at: usize) -> Option<u64> {
    Some(u64::from_be_bytes(b.get(at..at + 8)?.try_into().ok()?))
}

fn find<'a>(list: &'a [Mp4Box], kind: &[u8; 4]) -> Option<&'a Mp4Box> {
    list.iter().find(|x| &x.kind == kind)
}

/// The handler type of a `trak` (`vide`, `soun`, `meta`, …).
fn handler(b: &[u8], trak: &Mp4Box) -> Result<Option<[u8; 4]>> {
    let kids = boxes(b, trak.body, trak.end)?;
    let Some(mdia) = find(&kids, b"mdia") else {
        return Ok(None);
    };
    let kids = boxes(b, mdia.body, mdia.end)?;
    Ok(find(&kids, b"hdlr")
        .and_then(|h| b.get(h.body + 8..h.body + 12))
        .map(|t| t.try_into().unwrap()))
}

/// Byte ranges of every sample of a track (from `stsz`, `stsc` and `stco`/`co64`).
fn sample_ranges(b: &[u8], trak: &Mp4Box) -> Option<Vec<(usize, usize)>> {
    let mut list = boxes(b, trak.body, trak.end).ok()?;
    for kind in [b"mdia", b"minf", b"stbl"] {
        let next = find(&list, kind)?;
        list = boxes(b, next.body, next.end).ok()?;
    }
    let stsz = find(&list, b"stsz")?;
    let fixed = be32(b, stsz.body + 4)? as usize;
    let count = be32(b, stsz.body + 8)? as usize;
    let size = |i: usize| -> Option<usize> {
        if fixed != 0 {
            Some(fixed)
        } else {
            be32(b, stsz.body + 12 + 4 * i).map(|s| s as usize)
        }
    };
    let offsets: Vec<u64> = if let Some(stco) = find(&list, b"stco") {
        let n = be32(b, stco.body + 4)? as usize;
        (0..n.min((stco.end - stco.body) / 4))
            .map(|i| be32(b, stco.body + 8 + 4 * i).map(u64::from))
            .collect::<Option<_>>()?
    } else {
        let co64 = find(&list, b"co64")?;
        let n = be32(b, co64.body + 4)? as usize;
        (0..n.min((co64.end - co64.body) / 8))
            .map(|i| be64(b, co64.body + 8 + 8 * i))
            .collect::<Option<_>>()?
    };
    let stsc = find(&list, b"stsc")?;
    let entries = (be32(b, stsc.body + 4)? as usize).min((stsc.end - stsc.body) / 12);
    let runs: Vec<(usize, usize)> = (0..entries)
        .map(|i| {
            Some((
                be32(b, stsc.body + 8 + 12 * i)? as usize,
                be32(b, stsc.body + 12 + 12 * i)? as usize,
            ))
        })
        .collect::<Option<_>>()?;
    let mut out = vec![];
    let mut sample = 0;
    for (index, offset) in offsets.iter().enumerate() {
        let chunk = index + 1;
        let per = runs
            .iter()
            .rev()
            .find(|(first, _)| *first <= chunk)
            .map(|r| r.1)
            .unwrap_or(0);
        let mut at = *offset as usize;
        for _ in 0..per {
            if sample >= count {
                break;
            }
            let s = size(sample)?;
            out.push((at, at.saturating_add(s)));
            at = at.saturating_add(s);
            sample += 1;
        }
    }
    Some(out)
}

fn mp4_walk(b: &mut Vec<u8>, from: usize, to: usize, depth: u8) -> Result<()> {
    let list = boxes(b, from, to)?;
    for x in &list {
        match &x.kind {
            b"udta" | b"meta" | b"uuid" | b"free" | b"skip" | b"wide" | b"XMP_" | b"pnot"
            | b"PICT" => {
                // Keep a large `free` box's 64-bit size; only its body is zeroed.
                blank(b, x)
            }
            b"trak" => match handler(b, x)? {
                Some(h) if &h == b"vide" || &h == b"soun" => mp4_walk(b, x.body, x.end, depth + 1)?,
                _ => {
                    let len = b.len();
                    for (start, end) in sample_ranges(b, x).unwrap_or_default() {
                        let (start, end) = (start.min(len), end.min(len));
                        b[start..end].fill(0);
                    }
                    blank(b, x);
                }
            },
            b"moov" | b"mdia" | b"minf" | b"edts" if depth < 6 => {
                mp4_walk(b, x.body, x.end, depth + 1)?
            }
            b"mvhd" | b"tkhd" | b"mdhd" => {
                let version = *b.get(x.body).ok_or(MetaError("invalid_mp4"))?;
                let n = if version == 1 { 16 } else { 8 };
                let at = x.body + 4;
                if at + n > x.end {
                    return Err(MetaError("invalid_mp4"));
                }
                b[at..at + n].fill(0);
            }
            b"hdlr" => {
                // version/flags, pre_defined, handler type, 12 reserved bytes, then the name.
                let name = x.body + 24;
                if name < x.end {
                    b[name..x.end].fill(0);
                }
            }
            _ => {}
        }
    }
    Ok(())
}

fn mp4(b: &[u8], ai: bool) -> Result<Vec<u8>> {
    let mut out = b.to_vec();
    let top = boxes(&out, 0, out.len())?;
    if find(&top, b"moov").is_none() {
        return Err(MetaError("invalid_mp4"));
    }
    mp4_walk(&mut out, 0, b.len(), 0)?;
    if ai {
        // A last box that ran "to the end of the file" gets its real size first.
        if let Some(last) = top.last() {
            if be32(&out, last.start) == Some(0) {
                let size =
                    u32::try_from(last.end - last.start).map_err(|_| MetaError("invalid_mp4"))?;
                out[last.start..last.start + 4].copy_from_slice(&size.to_be_bytes());
            }
        }
        let packet = ai_xmp();
        let size = 8 + 16 + packet.len();
        out.extend_from_slice(&(size as u32).to_be_bytes());
        out.extend_from_slice(b"uuid");
        out.extend_from_slice(&MP4_XMP);
        out.extend_from_slice(packet.as_bytes());
    }
    Ok(out)
}

#[cfg(test)]
mod tests;
