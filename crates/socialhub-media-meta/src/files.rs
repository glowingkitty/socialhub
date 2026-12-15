//! Files sent in chats (owner decision, 6 Dec 2026; docs/specs/chat-files.md "Metadata").
//!
//! Every file leaves the device without the metadata its format carries, before it is
//! encrypted. The content stays byte for byte; only metadata is removed or overwritten. A file
//! this module can't read with certainty is sent unchanged ([`Cleaned::removed`] is `false`):
//! a cleaner must never break a file.
//!
//! - Photos and videos (JPEG, PNG, WebP, GIF, MP4/MOV/M4A): [`crate::clean`].
//! - HEIC/AVIF: the Exif item becomes an empty Exif block and XMP items blank packets, in place
//!   (nothing moves, so every offset stays right).
//! - PDF: every document information dictionary is emptied in place and its trailer reference
//!   blanked; every XMP metadata stream becomes a blank packet of the same length. Encrypted
//!   PDFs are sent unchanged.
//! - Word, Excel, PowerPoint (OOXML) and OpenDocument: `docProps/core.xml`, `app.xml`,
//!   `custom.xml` and `meta.xml` are replaced by empty ones (stored, not compressed); every other
//!   entry is copied byte for byte. ZIP64 and encrypted archives are sent unchanged.
//! - MP3: ID3v2 (start and end), ID3v1 and APEv2 tags are removed.
//! - FLAC: Vorbis comments, pictures, application blocks and padding are removed.
//! - Ogg Vorbis and Opus: the comment header is replaced by one without comments (the encoder
//!   name stays) and the following pages renumbered.
//! - WAV: everything but the sound format, data and cue/sampler chunks is removed.
//! - WebM/Matroska: title, muxing and writing application, track names and the date are
//!   cleared, tags and attachments become `Void` elements of the same size.
use super::*;

/// The outcome of [`clean_file`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Cleaned {
    pub bytes: Vec<u8>,
    /// `true`: the format is known and its metadata is gone. `false`: sent as it was.
    pub removed: bool,
    /// The format as detected (`"pdf"`, `"docx-family"`, …) or `"other"`.
    pub format: &'static str,
}

/// `bytes` without metadata, or unchanged when the format is unknown or can't be cleaned safely.
pub fn clean_file(bytes: &[u8]) -> Cleaned {
    let (format, result) = clean_known(bytes);
    match result {
        Some(Ok(clean)) => Cleaned {
            bytes: clean,
            removed: true,
            format,
        },
        _ => Cleaned {
            bytes: bytes.to_vec(),
            removed: false,
            format,
        },
    }
}

/// Document classification for the 10 MiB limit. Do not copy document properties into metadata.
pub fn is_document(filename: &str, mime: &str, bytes: &[u8]) -> bool {
    let extension = filename
        .rsplit('.')
        .next()
        .unwrap_or("")
        .to_ascii_lowercase();
    let mime = mime.to_ascii_lowercase();
    matches!(
        extension.as_str(),
        "pdf"
            | "doc"
            | "docx"
            | "docm"
            | "dot"
            | "dotx"
            | "dotm"
            | "xls"
            | "xlsx"
            | "xlsm"
            | "xlsb"
            | "xlt"
            | "xltx"
            | "xltm"
            | "ppt"
            | "pptx"
            | "pptm"
            | "pps"
            | "ppsx"
            | "ppsm"
            | "pot"
            | "potx"
            | "potm"
            | "csv"
            | "tsv"
            | "txt"
            | "md"
            | "markdown"
            | "rtf"
            | "odt"
            | "ods"
            | "odp"
            | "pages"
            | "numbers"
            | "key"
    ) || [
        "application/pdf",
        "application/rtf",
        "application/msword",
        "text/csv",
        "text/plain",
        "text/markdown",
        "text/tab-separated-values",
    ]
    .contains(&mime.as_str())
        || [
            "application/vnd.openxmlformats",
            "application/vnd.oasis.opendocument",
            "application/vnd.ms-excel",
            "application/vnd.ms-powerpoint",
            "application/vnd.ms-word",
            "application/vnd.apple.pages",
            "application/vnd.apple.numbers",
            "application/vnd.apple.keynote",
        ]
        .iter()
        .any(|prefix| mime.starts_with(prefix))
        || bytes.starts_with(b"%PDF-")
        || (bytes.starts_with(b"PK\x03\x04") && zip_kind(bytes).is_some())
}

pub const MAX_DOCUMENT_BYTES: u64 = 10 * 1024 * 1024;

/// A short prefix is enough to rule out most opaque files. ZIP files may carry an office
/// document whose identifying entries are near the end, so always defer them to the cleaner.
pub fn may_have_file_metadata(head: &[u8]) -> bool {
    head.starts_with(b"PK\x03\x04") || clean_known(head).1.is_some()
}

fn clean_known(b: &[u8]) -> (&'static str, Option<Result<Vec<u8>>>) {
    if let Some(k) = kind(b) {
        // Only the ISO and QuickTime brands of video and sound: other `ftyp` files (camera raw
        // files, for example) keep data in boxes a video cleaner would blank.
        if k == Kind::Mp4 && !MP4_BRANDS.contains(&&b[8..12]) {
            return ("other", None);
        }
        let name = match k {
            Kind::Jpeg => "jpeg",
            Kind::Png => "png",
            Kind::Webp => "webp",
            Kind::Gif => "gif",
            Kind::Mp4 => "mp4",
        };
        return (name, Some(clean(b, false)));
    }
    if b.len() >= 12 && &b[4..8] == b"ftyp" && HEIF_BRANDS.contains(&&b[8..12]) {
        return ("heif", Some(heif(b)));
    }
    if b.starts_with(b"%PDF-") {
        return ("pdf", Some(pdf(b)));
    }
    if b.starts_with(b"PK\x03\x04") {
        return match zip_kind(b) {
            Some(Office::Ooxml) => ("ooxml", Some(office(b, Office::Ooxml))),
            Some(Office::Odf) => ("opendocument", Some(office(b, Office::Odf))),
            None => ("zip", None),
        };
    }
    if b.starts_with(b"fLaC") {
        return ("flac", Some(flac(b)));
    }
    if b.starts_with(b"OggS") {
        return ("ogg", Some(ogg(b)));
    }
    if b.len() >= 12 && &b[..4] == b"RIFF" && &b[8..12] == b"WAVE" {
        return ("wav", Some(wav(b)));
    }
    if b.starts_with(&[0x1A, 0x45, 0xDF, 0xA3]) {
        return ("matroska", Some(matroska(b)));
    }
    if b.starts_with(b"ID3") || (b.len() > 1 && b[0] == 0xFF && b[1] & 0xE0 == 0xE0) {
        return ("mp3", Some(mp3(b)));
    }
    ("other", None)
}

const MP4_BRANDS: [&[u8]; 22] = [
    b"isom", b"iso2", b"iso3", b"iso4", b"iso5", b"iso6", b"mp41", b"mp42", b"qt  ", b"M4A ",
    b"M4V ", b"M4B ", b"avc1", b"3gp4", b"3gp5", b"3gp6", b"3g2a", b"MSNV", b"dash", b"mmp4",
    b"f4v ", b"XAVC",
];
const HEIF_BRANDS: [&[u8]; 9] = [
    b"heic", b"heix", b"hevc", b"heim", b"heis", b"mif1", b"msf1", b"avif", b"avis",
];

fn le16(b: &[u8], at: usize) -> Option<u16> {
    Some(u16::from_le_bytes(b.get(at..at + 2)?.try_into().ok()?))
}
fn le32(b: &[u8], at: usize) -> Option<u32> {
    Some(u32::from_le_bytes(b.get(at..at + 4)?.try_into().ok()?))
}
fn position(hay: &[u8], needle: &[u8], from: usize) -> Option<usize> {
    if needle.is_empty() || from >= hay.len() {
        return None;
    }
    let first = needle[0];
    let mut i = from;
    while i + needle.len() <= hay.len() {
        i += hay[i..hay.len() - needle.len() + 1]
            .iter()
            .position(|&c| c == first)?;
        if &hay[i..i + needle.len()] == needle {
            return Some(i);
        }
        i += 1;
    }
    None
}

/// An empty XMP packet padded with spaces to `len` bytes (only spaces when it doesn't fit).
fn blank_xmp(len: usize) -> Vec<u8> {
    let packet = b"<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?><x:xmpmeta xmlns:x=\"adobe:ns:meta/\"/><?xpacket end=\"w\"?>";
    let mut out = if packet.len() <= len {
        packet.to_vec()
    } else {
        vec![]
    };
    out.resize(len, b' ');
    out
}

// ---- HEIF / AVIF --------------------------------------------------------------------------

/// An Exif item with an empty TIFF directory: offset 0, "MM", 42, IFD at 8 with no entries.
const EMPTY_EXIF: [u8; 18] = [0, 0, 0, 0, b'M', b'M', 0, 42, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0];

fn heif(b: &[u8]) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_heif");
    let mut out = b.to_vec();
    let top = boxes(b, 0, b.len())?;
    let Some(meta) = find(&top, b"meta") else {
        return Ok(out);
    };
    // `meta` is a full box: 4 bytes of version and flags before its children.
    let kids = boxes(b, meta.body + 4, meta.end)?;
    let (Some(iinf), Some(iloc)) = (find(&kids, b"iinf"), find(&kids, b"iloc")) else {
        return Ok(out);
    };
    // Which items are metadata: `Exif`, or `mime` with the XMP content type.
    let mut exif_items = vec![];
    let mut xmp_items = vec![];
    let version = *b.get(iinf.body).ok_or(BAD)?;
    let first = iinf.body + 4 + if version == 0 { 2 } else { 4 };
    for infe in boxes(b, first, iinf.end)? {
        if &infe.kind != b"infe" {
            continue;
        }
        let v = *b.get(infe.body).ok_or(BAD)?;
        if v < 2 {
            continue;
        }
        let mut at = infe.body + 4;
        let id = if v == 2 {
            at += 2;
            be16(b, at - 2).ok_or(BAD)? as u32
        } else {
            at += 4;
            be32(b, at - 4).ok_or(BAD)?
        };
        at += 2; // protection index
        let kind = b.get(at..at + 4).ok_or(BAD)?;
        at += 4;
        if kind == b"Exif" {
            exif_items.push(id);
        } else if kind == b"mime" {
            // item_name, then content_type, both zero-terminated.
            let rest = b.get(at..infe.end).ok_or(BAD)?;
            let name_end = rest.iter().position(|&c| c == 0).ok_or(BAD)?;
            let ct = &rest[name_end + 1..];
            let ct = &ct[..ct.iter().position(|&c| c == 0).unwrap_or(ct.len())];
            if ct == b"application/rdf+xml" {
                xmp_items.push(id);
            }
        }
    }
    if exif_items.is_empty() && xmp_items.is_empty() {
        return Ok(out);
    }
    let idat = find(&kids, b"idat").map(|x| (x.body, x.end));
    for (id, ranges) in iloc_extents(b, iloc, idat)? {
        let exif = exif_items.contains(&id);
        if !exif && !xmp_items.contains(&id) {
            continue;
        }
        let total: usize = ranges.iter().map(|(s, e)| e - s).sum();
        let mut fill = if exif {
            if total < EMPTY_EXIF.len() {
                return Err(BAD);
            }
            let mut f = EMPTY_EXIF.to_vec();
            f.resize(total, 0);
            f
        } else {
            blank_xmp(total)
        };
        for (start, end) in ranges {
            let rest = fill.split_off(end - start);
            out[start..end].copy_from_slice(&fill);
            fill = rest;
        }
    }
    Ok(out)
}

fn be16(b: &[u8], at: usize) -> Option<u16> {
    Some(u16::from_be_bytes(b.get(at..at + 2)?.try_into().ok()?))
}
fn be_n(b: &[u8], at: usize, n: usize) -> Option<u64> {
    let mut v = 0u64;
    for i in 0..n {
        v = (v << 8) | *b.get(at + i)? as u64;
    }
    Some(v)
}

/// Every item's byte ranges in the file (`iloc` construction methods 0 and 1).
/// An item id with the byte ranges of its data.
type ItemRanges = (u32, Vec<(usize, usize)>);

fn iloc_extents(b: &[u8], iloc: &Mp4Box, idat: Option<(usize, usize)>) -> Result<Vec<ItemRanges>> {
    const BAD: MetaError = MetaError("invalid_heif");
    let v = *b.get(iloc.body).ok_or(BAD)?;
    if v > 2 {
        return Err(BAD);
    }
    let mut at = iloc.body + 4;
    let sizes = *b.get(at).ok_or(BAD)?;
    let more = *b.get(at + 1).ok_or(BAD)?;
    let (off_size, len_size) = ((sizes >> 4) as usize, (sizes & 15) as usize);
    let (base_size, index_size) = ((more >> 4) as usize, (more & 15) as usize);
    at += 2;
    let count = if v < 2 {
        at += 2;
        be16(b, at - 2).ok_or(BAD)? as u32
    } else {
        at += 4;
        be32(b, at - 4).ok_or(BAD)?
    };
    let mut out = vec![];
    for _ in 0..count {
        let id = if v < 2 {
            at += 2;
            be16(b, at - 2).ok_or(BAD)? as u32
        } else {
            at += 4;
            be32(b, at - 4).ok_or(BAD)?
        };
        let method = if v >= 1 {
            at += 2;
            be16(b, at - 2).ok_or(BAD)? & 15
        } else {
            0
        };
        at += 2; // data reference index
        let base = be_n(b, at, base_size).ok_or(BAD)? as usize;
        at += base_size;
        let extents = be16(b, at).ok_or(BAD)?;
        at += 2;
        let mut ranges = vec![];
        for _ in 0..extents {
            if v >= 1 {
                at += index_size;
            }
            let off = be_n(b, at, off_size).ok_or(BAD)? as usize;
            at += off_size;
            let len = be_n(b, at, len_size).ok_or(BAD)? as usize;
            at += len_size;
            let (origin, limit) = match method {
                0 => (0, b.len()),
                1 => idat.ok_or(BAD)?,
                _ => {
                    ranges.clear();
                    break;
                }
            };
            let start = origin
                .checked_add(base)
                .and_then(|s| s.checked_add(off))
                .ok_or(BAD)?;
            let end = start.checked_add(len).ok_or(BAD)?;
            if len == 0 || end > limit {
                return Err(BAD);
            }
            ranges.push((start, end));
        }
        if at > iloc.end {
            return Err(BAD);
        }
        out.push((id, ranges));
    }
    Ok(out)
}

// ---- PDF ----------------------------------------------------------------------------------

fn is_space(c: u8) -> bool {
    matches!(c, b' ' | b'\t' | b'\r' | b'\n' | b'\x0c' | 0)
}
fn is_delim(c: u8) -> bool {
    is_space(c) || matches!(c, b'/' | b'<' | b'>' | b'[' | b']' | b'(' | b')' | b'%')
}
fn skip_space(b: &[u8], mut at: usize) -> usize {
    while at < b.len() && is_space(b[at]) {
        at += 1;
    }
    at
}
fn digits(b: &[u8], at: usize) -> Option<(u64, usize)> {
    let end = at
        + b.get(at..)?
            .iter()
            .take_while(|c| c.is_ascii_digit())
            .count();
    if end == at || end - at > 10 {
        return None;
    }
    Some((std::str::from_utf8(&b[at..end]).ok()?.parse().ok()?, end))
}

/// The end (exclusive) of the PDF object starting at `at`: a dictionary, array, string, name or
/// a plain token.
fn pdf_value_end(b: &[u8], at: usize) -> Option<usize> {
    match *b.get(at)? {
        b'<' if b.get(at + 1) == Some(&b'<') => pdf_dict_end(b, at),
        b'<' => Some(position(b, b">", at + 1)? + 1),
        b'(' => pdf_string_end(b, at),
        b'[' => {
            let mut i = at + 1;
            loop {
                i = skip_space(b, i);
                match *b.get(i)? {
                    b']' => return Some(i + 1),
                    _ => i = pdf_value_end(b, i)?,
                }
            }
        }
        b'/' => {
            let mut i = at + 1;
            while i < b.len() && !is_delim(b[i]) {
                i += 1;
            }
            Some(i)
        }
        _ => {
            let mut i = at;
            while i < b.len() && !is_delim(b[i]) {
                i += 1;
            }
            (i > at).then_some(i)
        }
    }
}
fn pdf_string_end(b: &[u8], at: usize) -> Option<usize> {
    let mut depth = 0usize;
    let mut i = at;
    while i < b.len() {
        match b[i] {
            b'\\' => i += 1,
            b'(' => depth += 1,
            b')' => {
                depth -= 1;
                if depth == 0 {
                    return Some(i + 1);
                }
            }
            _ => {}
        }
        i += 1;
    }
    None
}
/// `<< … >>` starting at `at`: the index after the closing `>>`.
fn pdf_dict_end(b: &[u8], at: usize) -> Option<usize> {
    let mut i = at + 2;
    loop {
        i = skip_space(b, i);
        match (*b.get(i)?, b.get(i + 1).copied()) {
            (b'>', Some(b'>')) => return Some(i + 2),
            (b'%', _) => i = i + b.get(i..)?.iter().position(|&c| c == b'\n' || c == b'\r')?,
            _ => i = pdf_value_end(b, i)?,
        }
    }
}
/// The dictionary's keys with the span of key and value: `(name, key start, value end)`.
fn pdf_entries(b: &[u8], dict: usize, end: usize) -> Option<Vec<(Vec<u8>, usize, usize)>> {
    let mut out = vec![];
    let mut i = dict + 2;
    loop {
        i = skip_space(b, i);
        if i + 2 > end {
            return None;
        }
        if &b[i..i + 2] == b">>" {
            return Some(out);
        }
        if b[i] != b'/' {
            return None;
        }
        let key_end = pdf_value_end(b, i)?;
        let value = skip_space(b, key_end);
        let value_end = pdf_value_end(b, value)?;
        // An indirect reference `12 0 R` is three tokens.
        let mut stop = value_end;
        if b[value].is_ascii_digit() {
            let a = skip_space(b, value_end);
            if let Some((_, g_end)) = digits(b, a) {
                let r = skip_space(b, g_end);
                if b.get(r) == Some(&b'R') && b.get(r + 1).is_none_or(|&c| is_delim(c)) {
                    stop = r + 1;
                }
            }
        }
        out.push((b[i + 1..key_end].to_vec(), i, stop));
        i = stop;
    }
}

/// Every `N G obj` with the position after `obj`.
fn pdf_objects(b: &[u8]) -> Vec<(u64, u64, usize)> {
    let mut out = vec![];
    let mut from = 0;
    while let Some(at) = position(b, b"obj", from) {
        from = at + 3;
        if at == 0 || !is_space(b[at - 1]) || b.get(at + 3).is_some_and(|&c| !is_delim(c)) {
            continue;
        }
        // Walk back over "G " and "N ".
        let mut i = at;
        while i > 0 && is_space(b[i - 1]) {
            i -= 1;
        }
        let g_end = i;
        while i > 0 && b[i - 1].is_ascii_digit() {
            i -= 1;
        }
        let g_start = i;
        while i > 0 && is_space(b[i - 1]) {
            i -= 1;
        }
        let n_end = i;
        while i > 0 && b[i - 1].is_ascii_digit() {
            i -= 1;
        }
        if g_start == g_end || n_end == i || n_end == g_start {
            continue;
        }
        if let (Some((n, _)), Some((g, _))) = (digits(b, i), digits(b, g_start)) {
            out.push((n, g, at + 3));
        }
    }
    out
}

fn pdf(b: &[u8]) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_pdf");
    if position(b, b"/Encrypt", 0).is_some() {
        return Err(MetaError("encrypted_pdf"));
    }
    let mut out = b.to_vec();
    // Trailer references to the document information dictionary.
    let mut info = vec![];
    let mut from = 0;
    while let Some(at) = position(b, b"/Info", from) {
        from = at + 5;
        // `/Info` itself, not a longer name.
        if b.get(at + 5).is_none_or(|&c| !is_delim(c)) {
            continue;
        }
        let n_at = skip_space(b, at + 5);
        let Some((n, n_end)) = digits(b, n_at) else {
            continue;
        };
        let Some((g, g_end)) = digits(b, skip_space(b, n_end)) else {
            continue;
        };
        let r = skip_space(b, g_end);
        if b.get(r) != Some(&b'R') {
            continue;
        }
        info.push((n, g));
        out[at..=r].fill(b' ');
    }
    for (n, g, after) in pdf_objects(b) {
        let dict = skip_space(b, after);
        if !b[dict..].starts_with(b"<<") {
            continue;
        }
        let info_dict = info.contains(&(n, g));
        let Some(end) = pdf_dict_end(b, dict) else {
            // Text that only looks like an object (inside binary data) is skipped; the
            // information dictionary itself must be readable.
            if info_dict {
                return Err(BAD);
            }
            continue;
        };
        if info_dict {
            out[dict + 2..end - 2].fill(b' ');
            continue;
        }
        let Some(entries) = pdf_entries(b, dict, end) else {
            continue;
        };
        let squeezed = |name: &[u8]| -> Option<Vec<u8>> {
            let (_, s, e) = entries.iter().find(|(k, _, _)| k == name)?;
            Some(
                b[*s..*e]
                    .iter()
                    .copied()
                    .filter(|c| !is_space(*c))
                    .collect(),
            )
        };
        if squeezed(b"Type").as_deref() != Some(b"/Type/Metadata") {
            continue;
        }
        // A metadata stream: blank XMP of the same length, no longer compressed.
        let kw = skip_space(b, end);
        if !b[kw..].starts_with(b"stream") {
            continue;
        }
        let mut data = kw + 6;
        if b.get(data) == Some(&b'\r') {
            data += 1;
        }
        if b.get(data) != Some(&b'\n') {
            return Err(BAD);
        }
        data += 1;
        let direct = squeezed(b"Length").and_then(|v| {
            let v = v.strip_prefix(b"/Length")?;
            std::str::from_utf8(v).ok()?.parse::<usize>().ok()
        });
        let data_end = match direct {
            Some(len) => data.checked_add(len).filter(|&e| e <= b.len()).ok_or(BAD)?,
            None => {
                let mut e = position(b, b"endstream", data).ok_or(BAD)?;
                if e > data && b[e - 1] == b'\n' {
                    e -= 1;
                }
                if e > data && b[e - 1] == b'\r' {
                    e -= 1;
                }
                e
            }
        };
        for (k, s, e) in &entries {
            if k == b"Filter" || k == b"DecodeParms" {
                out[*s..*e].fill(b' ');
            }
        }
        out[data..data_end].copy_from_slice(&blank_xmp(data_end - data));
    }
    Ok(out)
}

// ---- OOXML and OpenDocument (ZIP) ---------------------------------------------------------

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Office {
    Ooxml,
    Odf,
}

struct ZipEntry {
    /// Offset of the central directory record.
    record: usize,
    record_len: usize,
    name: Vec<u8>,
    local: usize,
    flags: u16,
}

struct Zip {
    entries: Vec<ZipEntry>,
    dir: usize,
    eocd: usize,
}

fn zip(b: &[u8]) -> Option<Zip> {
    let from = b.len().saturating_sub(22 + 65535);
    let eocd = (from..=b.len().checked_sub(22)?)
        .rev()
        .find(|&i| b[i..i + 4] == [0x50, 0x4B, 0x05, 0x06])?;
    // One disk, no ZIP64.
    if le16(b, eocd + 4)? != 0 || le16(b, eocd + 6)? != 0 {
        return None;
    }
    if eocd >= 20 && b[eocd - 20..eocd - 16] == [0x50, 0x4B, 0x06, 0x07] {
        return None;
    }
    let count = le16(b, eocd + 10)?;
    let dir = le32(b, eocd + 16)? as usize;
    if count == 0xFFFF || dir as u32 == u32::MAX || dir > eocd {
        return None;
    }
    let mut entries = vec![];
    let mut at = dir;
    for _ in 0..count {
        if b.get(at..at + 4)? != [0x50, 0x4B, 0x01, 0x02] {
            return None;
        }
        let name_len = le16(b, at + 28)? as usize;
        let len = 46 + name_len + le16(b, at + 30)? as usize + le16(b, at + 32)? as usize;
        let local = le32(b, at + 42)? as usize;
        if at + len > eocd || local >= dir || b.get(local..local + 4)? != [0x50, 0x4B, 3, 4] {
            return None;
        }
        entries.push(ZipEntry {
            record: at,
            record_len: len,
            name: b[at + 46..at + 46 + name_len].to_vec(),
            local,
            flags: le16(b, at + 8)?,
        });
        at += len;
    }
    Some(Zip { entries, dir, eocd })
}

/// A public document is a PDF, simple CSV, or one of the macro-free Office packages
/// supported by the preview renderer. Its name is not proof of its format.
pub fn public_document_mime(name: &str, bytes: &[u8]) -> Option<&'static str> {
    use std::{collections::BTreeSet, io::Read};
    if bytes.is_empty() || bytes.len() as u64 > MAX_DOCUMENT_BYTES {
        return None;
    }
    let extension = name.rsplit_once('.')?.1.to_ascii_lowercase();
    let (main, content_type, mime) = match extension.as_str() {
        "pdf" => return bytes.starts_with(b"%PDF-").then_some("application/pdf"),
        "csv" | "tsv" | "txt" | "md" | "markdown" => {
            let text = std::str::from_utf8(bytes).ok()?;
            let mime = match extension.as_str() {
                "csv" => "text/csv",
                "tsv" => "text/tab-separated-values",
                "md" | "markdown" => "text/markdown",
                _ => "text/plain",
            };
            return text
                .chars()
                .all(|c| !c.is_control() || matches!(c, '\r' | '\n' | '\t'))
                .then_some(mime);
        }
        "docx" => (
            "word/document.xml",
            "wordprocessingml.document.main",
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        ),
        "xlsx" => (
            "xl/workbook.xml",
            "spreadsheetml.sheet.main",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        ),
        "pptx" => (
            "ppt/presentation.xml",
            "presentationml.presentation.main",
            "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        ),
        _ => return None,
    };
    let archive = zip(bytes)?;
    let mut names = BTreeSet::new();
    let mut types = None;
    let mut has_main = false;
    for entry in &archive.entries {
        let local = entry.local;
        let name_len = le16(bytes, local + 26)? as usize;
        let start = local + 30;
        let local_name = bytes.get(start..start + name_len)?;
        let name = std::str::from_utf8(&entry.name).ok()?.to_ascii_lowercase();
        if local_name != entry.name
            || !names.insert(name.clone())
            || le16(bytes, local + 6)? != entry.flags
            || entry.flags & 1 != 0
            || name.split('/').any(|p| p == "..")
            || name.contains('\\')
            || name.starts_with('/')
            || name.contains("vbaproject")
            || name.contains("/activex/")
            || name.contains("/embeddings/")
            || name.contains("/macrosheets/")
            || name.contains("/dialogsheets/")
            || name.ends_with(".exe")
            || name.ends_with(".dll")
        {
            return None;
        }
        has_main |= name == main;
        if entry.name == b"[Content_Types].xml" {
            let data_start = start + name_len + le16(bytes, local + 28)? as usize;
            let size = le32(bytes, entry.record + 20)? as usize;
            let end = data_start.checked_add(size)?;
            if end > archive.dir {
                return None;
            }
            let packed = bytes.get(data_start..end)?;
            // Read only the content-types table, with a bound independent of ZIP headers.
            const LIMIT: usize = 256 * 1024;
            let mut types_bytes = Vec::new();
            match le16(bytes, local + 8)? {
                0 if size <= LIMIT => types_bytes.extend_from_slice(packed),
                8 => {
                    flate2::read::DeflateDecoder::new(packed)
                        .take((LIMIT + 1) as u64)
                        .read_to_end(&mut types_bytes)
                        .ok()?;
                }
                _ => return None,
            }
            if types_bytes.len() > LIMIT {
                return None;
            }
            types = Some(String::from_utf8(types_bytes).ok()?.to_ascii_lowercase());
        }
    }
    let types = types?;
    if !has_main
        || types.contains("macroenabled")
        || types.contains("vbaproject")
        || types.contains("activex")
        || types.contains("macrosheet")
        || !types.contains(&format!(
            "application/vnd.openxmlformats-officedocument.{content_type}+xml"
        ))
    {
        return None;
    }
    Some(mime)
}

fn zip_kind(b: &[u8]) -> Option<Office> {
    let z = zip(b)?;
    if z.entries.iter().any(|e| e.name == b"[Content_Types].xml") {
        return Some(Office::Ooxml);
    }
    let first = z.entries.iter().min_by_key(|e| e.local)?;
    // OpenDocument: `mimetype` first, stored, naming an OpenDocument type.
    if first.name == b"mimetype" && le16(b, first.local + 8)? == 0 {
        let data = first.local + 30 + le16(b, first.local + 26)? as usize;
        let data = data + le16(b, first.local + 28)? as usize;
        if b.get(data..)?
            .starts_with(b"application/vnd.oasis.opendocument")
        {
            return Some(Office::Odf);
        }
    }
    None
}

const XML: &str = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n";

/// The empty replacement for a metadata part, if `name` is one.
fn office_part(kind: Office, name: &[u8]) -> Option<String> {
    let body = match (kind, name) {
        (Office::Ooxml, b"docProps/core.xml") => "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:dcmitype=\"http://purl.org/dc/dcmitype/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"></cp:coreProperties>",
        (Office::Ooxml, b"docProps/app.xml") => "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\" xmlns:vt=\"http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes\"></Properties>",
        (Office::Ooxml, b"docProps/custom.xml") => "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/custom-properties\" xmlns:vt=\"http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes\"></Properties>",
        (Office::Odf, b"meta.xml") => "<office:document-meta xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" office:version=\"1.2\"><office:meta/></office:document-meta>",
        _ => return None,
    };
    Some(format!("{XML}{body}"))
}

/// CRC-32 as ZIP uses it (reflected, polynomial 0xEDB88320).
pub(crate) fn crc32(data: &[u8]) -> u32 {
    let mut crc = !0u32;
    for &byte in data {
        crc ^= byte as u32;
        for _ in 0..8 {
            crc = if crc & 1 != 0 {
                (crc >> 1) ^ 0xEDB8_8320
            } else {
                crc >> 1
            };
        }
    }
    !crc
}

fn office(b: &[u8], kind: Office) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_zip");
    let z = zip(b).ok_or(BAD)?;
    if !z
        .entries
        .iter()
        .any(|e| office_part(kind, &e.name).is_some())
    {
        return Ok(b.to_vec());
    }
    if z.entries.iter().any(|e| e.flags & 1 != 0) {
        return Err(MetaError("encrypted_zip"));
    }
    let mut order: Vec<usize> = (0..z.entries.len()).collect();
    order.sort_by_key(|&i| z.entries[i].local);
    if order
        .windows(2)
        .any(|w| z.entries[w[0]].local == z.entries[w[1]].local)
    {
        return Err(BAD);
    }
    let first = order.first().map_or(z.dir, |&i| z.entries[i].local);
    let mut out = b[..first].to_vec();
    let mut moved = vec![0usize; z.entries.len()];
    let mut replaced: Vec<Option<(u32, usize)>> = vec![None; z.entries.len()];
    for (n, &i) in order.iter().enumerate() {
        let e = &z.entries[i];
        let next = order.get(n + 1).map_or(z.dir, |&j| z.entries[j].local);
        moved[i] = out.len();
        match office_part(kind, &e.name) {
            Some(part) => {
                let data = part.as_bytes();
                let crc = crc32(data);
                let len = u32::try_from(data.len()).map_err(|_| BAD)?;
                out.extend_from_slice(&[0x50, 0x4B, 3, 4, 20, 0]);
                out.extend_from_slice(&(e.flags & 0x0800).to_le_bytes());
                out.extend_from_slice(&[0, 0, 0, 0, 0x21, 0]); // stored; 1980-01-01 00:00
                out.extend_from_slice(&crc.to_le_bytes());
                out.extend_from_slice(&len.to_le_bytes());
                out.extend_from_slice(&len.to_le_bytes());
                out.extend_from_slice(&(e.name.len() as u16).to_le_bytes());
                out.extend_from_slice(&[0, 0]);
                out.extend_from_slice(&e.name);
                out.extend_from_slice(data);
                replaced[i] = Some((crc, data.len()));
            }
            None => out.extend_from_slice(&b[e.local..next]),
        }
    }
    let dir = out.len();
    for (i, e) in z.entries.iter().enumerate() {
        let record = &b[e.record..e.record + e.record_len];
        let offset = u32::try_from(moved[i]).map_err(|_| BAD)?;
        match replaced[i] {
            Some((crc, len)) => {
                let mut r = record[..46].to_vec();
                r[6..8].copy_from_slice(&20u16.to_le_bytes());
                r[8..10].copy_from_slice(&(e.flags & 0x0800).to_le_bytes());
                r[10..16].copy_from_slice(&[0, 0, 0, 0, 0x21, 0]);
                r[16..20].copy_from_slice(&crc.to_le_bytes());
                r[20..24].copy_from_slice(&(len as u32).to_le_bytes());
                r[24..28].copy_from_slice(&(len as u32).to_le_bytes());
                r[30..34].fill(0); // no extra field, no comment
                r[42..46].copy_from_slice(&offset.to_le_bytes());
                out.extend_from_slice(&r);
                out.extend_from_slice(&e.name);
            }
            None => {
                let mut r = record.to_vec();
                r[42..46].copy_from_slice(&offset.to_le_bytes());
                out.extend_from_slice(&r);
            }
        }
    }
    let size = u32::try_from(out.len() - dir).map_err(|_| BAD)?;
    let mut end = b[z.eocd..].to_vec();
    end[12..16].copy_from_slice(&size.to_le_bytes());
    end[16..20].copy_from_slice(&u32::try_from(dir).map_err(|_| BAD)?.to_le_bytes());
    out.extend_from_slice(&end);
    Ok(out)
}

// ---- MP3 ----------------------------------------------------------------------------------

fn syncsafe(b: &[u8], at: usize) -> Option<usize> {
    let s = b.get(at..at + 4)?;
    if s.iter().any(|&c| c & 0x80 != 0) {
        return None;
    }
    Some(s.iter().fold(0usize, |v, &c| (v << 7) | c as usize))
}

/// The span of `b` without ID3v2 tags in front and ID3v1, ID3v2 footer and APEv2 tags behind.
fn without_tags(b: &[u8]) -> Result<(usize, usize)> {
    const BAD: MetaError = MetaError("invalid_mp3");
    let mut start = 0;
    while b.len() >= start + 10 && &b[start..start + 3] == b"ID3" {
        let footer = if b[start + 5] & 0x10 != 0 { 10 } else { 0 };
        let size = syncsafe(b, start + 6).ok_or(BAD)?;
        start = start + 10 + size + footer;
        if start > b.len() {
            return Err(BAD);
        }
    }
    let mut end = b.len();
    loop {
        if end >= start + 128 && &b[end - 128..end - 125] == b"TAG" {
            end -= 128;
            if end >= start + 227 && &b[end - 227..end - 223] == b"TAG+" {
                end -= 227;
            }
        } else if end >= start + 32 && &b[end - 32..end - 24] == b"APETAGEX" {
            let size = le32(b, end - 20).ok_or(BAD)? as usize;
            let header = le32(b, end - 12).ok_or(BAD)? & 0x8000_0000 != 0;
            let total = size + if header { 32 } else { 0 };
            if total < 32 || total > end - start {
                return Err(BAD);
            }
            end -= total;
        } else if end >= start + 10 && &b[end - 10..end - 7] == b"3DI" {
            let total = syncsafe(b, end - 4).ok_or(BAD)? + 20;
            if total > end - start {
                return Err(BAD);
            }
            end -= total;
        } else {
            return Ok((start, end));
        }
    }
}

fn mp3(b: &[u8]) -> Result<Vec<u8>> {
    let (start, end) = without_tags(b)?;
    let rest = &b[start..end];
    if rest.starts_with(b"fLaC") {
        return flac(rest);
    }
    Ok(rest.to_vec())
}

// ---- FLAC ---------------------------------------------------------------------------------

fn flac(b: &[u8]) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_flac");
    let mut keep: Vec<(u8, &[u8])> = vec![];
    let mut pos = 4;
    loop {
        let header = *b.get(pos).ok_or(BAD)?;
        let len = be_n(b, pos + 1, 3).ok_or(BAD)? as usize;
        let body = b.get(pos + 4..pos + 4 + len).ok_or(BAD)?;
        let kind = header & 0x7F;
        if kind == 127 {
            return Err(BAD);
        }
        // STREAMINFO, SEEKTABLE and CUESHEET stay; comments, pictures, application data and
        // padding go.
        if matches!(kind, 0 | 3 | 5) {
            keep.push((kind, body));
        }
        pos += 4 + len;
        if header & 0x80 != 0 {
            break;
        }
    }
    if keep.first().map(|k| k.0) != Some(0) {
        return Err(BAD);
    }
    let mut out = b"fLaC".to_vec();
    let last = keep.len() - 1;
    for (i, (kind, body)) in keep.iter().enumerate() {
        out.push(kind | if i == last { 0x80 } else { 0 });
        out.extend_from_slice(&(body.len() as u32).to_be_bytes()[1..]);
        out.extend_from_slice(body);
    }
    out.extend_from_slice(&b[pos..]);
    Ok(out)
}

// ---- Ogg (Vorbis, Opus) -------------------------------------------------------------------

struct OggPage {
    start: usize,
    end: usize,
    flags: u8,
    serial: u32,
    seq: u32,
    lacing: Vec<u8>,
    data: usize,
}

fn ogg_pages(b: &[u8]) -> Option<Vec<OggPage>> {
    let mut out = vec![];
    let mut pos = 0;
    while pos < b.len() {
        if b.get(pos..pos + 4)? != b"OggS" || *b.get(pos + 4)? != 0 {
            return None;
        }
        let segments = *b.get(pos + 26)? as usize;
        let lacing = b.get(pos + 27..pos + 27 + segments)?.to_vec();
        let data = pos + 27 + segments;
        let end = data + lacing.iter().map(|&l| l as usize).sum::<usize>();
        if end > b.len() {
            return None;
        }
        out.push(OggPage {
            start: pos,
            end,
            flags: b[pos + 5],
            serial: le32(b, pos + 14)?,
            seq: le32(b, pos + 18)?,
            lacing,
            data,
        });
        pos = end;
    }
    Some(out)
}

/// Ogg's page checksum: CRC-32, polynomial 0x04C11DB7, not reflected, no final inversion.
fn ogg_crc(page: &[u8]) -> u32 {
    let mut crc = 0u32;
    for &byte in page {
        crc ^= (byte as u32) << 24;
        for _ in 0..8 {
            crc = if crc & 0x8000_0000 != 0 {
                (crc << 1) ^ 0x04C1_1DB7
            } else {
                crc << 1
            };
        }
    }
    crc
}

fn ogg_seal(page: &mut [u8]) {
    page[22..26].fill(0);
    let crc = ogg_crc(page);
    page[22..26].copy_from_slice(&crc.to_le_bytes());
}

/// Pages for whole packets, starting with a fresh page and ending with the last packet.
fn ogg_write(out: &mut Vec<u8>, packets: &[Vec<u8>], serial: u32, mut seq: u32) -> u32 {
    let mut segments: Vec<(u8, bool)> = vec![];
    for p in packets {
        let mut n = p.len();
        while n >= 255 {
            segments.push((255, false));
            n -= 255;
        }
        segments.push((n as u8, true));
    }
    let data: Vec<u8> = packets.concat();
    let mut at = 0;
    let mut continued = false;
    for chunk in segments.chunks(255) {
        let len: usize = chunk.iter().map(|s| s.0 as usize).sum();
        let start = out.len();
        out.extend_from_slice(b"OggS\0");
        out.push(if continued { 1 } else { 0 });
        let ends = chunk.iter().any(|s| s.1);
        out.extend_from_slice(&if ends { 0u64 } else { u64::MAX }.to_le_bytes());
        out.extend_from_slice(&serial.to_le_bytes());
        out.extend_from_slice(&seq.to_le_bytes());
        out.extend_from_slice(&[0; 4]);
        out.push(chunk.len() as u8);
        out.extend(chunk.iter().map(|s| s.0));
        out.extend_from_slice(&data[at..at + len]);
        ogg_seal(&mut out[start..]);
        at += len;
        continued = !chunk.last().is_some_and(|s| s.1);
        seq += 1;
    }
    seq
}

fn ogg(b: &[u8]) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_ogg");
    let pages = ogg_pages(b).ok_or(BAD)?;
    let first = pages.first().ok_or(BAD)?;
    // One logical stream (no video, no chained files).
    if first.flags & 2 == 0 || pages.iter().any(|p| p.serial != first.serial) {
        return Err(BAD);
    }
    // The header packets and the page where the last one ends.
    let mut packets: Vec<Vec<u8>> = vec![vec![]];
    let mut needed = usize::MAX;
    let mut header_pages = 0;
    'pages: for (i, page) in pages.iter().enumerate() {
        let mut at = page.data;
        for (k, &l) in page.lacing.iter().enumerate() {
            packets
                .last_mut()
                .unwrap()
                .extend_from_slice(&b[at..at + l as usize]);
            at += l as usize;
            if l == 255 {
                continue;
            }
            if packets.len() == 1 {
                needed = if packets[0].starts_with(b"OpusHead") {
                    2
                } else if packets[0].starts_with(b"\x01vorbis") {
                    3
                } else {
                    return Err(MetaError("unsupported_ogg"));
                };
                // The identification header is alone on the first page.
                if i != 0 || k + 1 != page.lacing.len() {
                    return Err(BAD);
                }
            }
            if packets.len() == needed {
                // Audio starts on a fresh page.
                if k + 1 != page.lacing.len() {
                    return Err(BAD);
                }
                header_pages = i + 1;
                break 'pages;
            }
            packets.push(vec![]);
        }
    }
    if header_pages == 0 {
        return Err(BAD);
    }
    let opus = needed == 2;
    let comment = &packets[1];
    let (magic, skip) = if opus {
        (&b"OpusTags"[..], 8)
    } else {
        (&b"\x03vorbis"[..], 7)
    };
    if !comment.starts_with(magic) {
        return Err(BAD);
    }
    let vendor_len = le32(comment, skip).ok_or(BAD)? as usize;
    let vendor = comment.get(skip + 4..skip + 4 + vendor_len).ok_or(BAD)?;
    let mut clean = magic.to_vec();
    clean.extend_from_slice(&(vendor_len as u32).to_le_bytes());
    clean.extend_from_slice(vendor);
    clean.extend_from_slice(&0u32.to_le_bytes());
    if !opus {
        clean.push(1); // framing bit
    }
    let mut out = b[..first.end].to_vec();
    let mut rest = vec![clean];
    rest.extend(packets.drain(2..));
    let next = ogg_write(&mut out, &rest, first.serial, first.seq.wrapping_add(1));
    let old_next = pages[header_pages - 1].seq.wrapping_add(1);
    for page in &pages[header_pages..] {
        let start = out.len();
        out.extend_from_slice(&b[page.start..page.end]);
        if next != old_next {
            let seq = page.seq.wrapping_sub(old_next).wrapping_add(next);
            out[start + 18..start + 22].copy_from_slice(&seq.to_le_bytes());
            ogg_seal(&mut out[start..]);
        }
    }
    Ok(out)
}

// ---- WAV ----------------------------------------------------------------------------------

fn wav(b: &[u8]) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_wav");
    let chunks = riff_chunks(b).map_err(|_| BAD)?;
    if !chunks.iter().any(|(k, _)| k == b"fmt ") || !chunks.iter().any(|(k, _)| k == b"data") {
        return Err(BAD);
    }
    let mut out = b"RIFF\0\0\0\0WAVE".to_vec();
    for (kind, data) in chunks {
        if !matches!(
            &kind,
            b"fmt " | b"fact" | b"data" | b"cue " | b"smpl" | b"inst"
        ) {
            continue;
        }
        out.extend_from_slice(&kind);
        out.extend_from_slice(&(data.len() as u32).to_le_bytes());
        out.extend_from_slice(data);
        if data.len() % 2 == 1 {
            out.push(0);
        }
    }
    let size = u32::try_from(out.len() - 8).map_err(|_| BAD)?;
    out[4..8].copy_from_slice(&size.to_le_bytes());
    Ok(out)
}

// ---- Matroska / WebM ----------------------------------------------------------------------

const SEGMENT: u32 = 0x1853_8067;
const SEEK_HEAD: u32 = 0x114D_9B74;
const INFO: u32 = 0x1549_A966;
const TRACKS: u32 = 0x1654_AE6B;
const CLUSTER: u32 = 0x1F43_B675;
const CUES: u32 = 0x1C53_BB6B;
const ATTACHMENTS: u32 = 0x1941_A469;
const CHAPTERS: u32 = 0x1043_A770;
const TAGS: u32 = 0x1254_C367;
const LEVEL1: [u32; 8] = [
    SEEK_HEAD,
    INFO,
    TRACKS,
    CLUSTER,
    CUES,
    ATTACHMENTS,
    CHAPTERS,
    TAGS,
];

struct Element {
    id: u32,
    start: usize,
    data: usize,
    /// `None`: unknown size (live recordings).
    end: Option<usize>,
}

fn element(b: &[u8], at: usize) -> Option<Element> {
    let first = *b.get(at)?;
    let id_len = first.leading_zeros() as usize + 1;
    if id_len > 4 {
        return None;
    }
    let id = be_n(b, at, id_len)? as u32;
    let s = *b.get(at + id_len)?;
    let size_len = s.leading_zeros() as usize + 1;
    if size_len > 8 {
        return None;
    }
    let raw = be_n(b, at + id_len, size_len)?;
    let value = raw & (u64::MAX >> (64 - 7 * size_len));
    let data = at + id_len + size_len;
    let unknown = value == (1u64 << (7 * size_len)) - 1;
    let end = if unknown {
        None
    } else {
        Some(data.checked_add(usize::try_from(value).ok()?)?)
    };
    Some(Element {
        id,
        start: at,
        data,
        end,
    })
}

fn children(b: &[u8], from: usize, to: usize) -> Option<Vec<Element>> {
    let mut out = vec![];
    let mut at = from;
    while at < to {
        let e = element(b, at)?;
        let end = e.end?;
        if end > to {
            return None;
        }
        at = end;
        out.push(e);
    }
    Some(out)
}

/// A `Void` element over `start..end` (at least 2 bytes).
fn void(out: &mut [u8], start: usize, end: usize) -> Option<()> {
    let total = end.checked_sub(start)?;
    if total < 2 {
        return None;
    }
    out[start..end].fill(0);
    out[start] = 0xEC;
    if total - 2 <= 126 {
        out[start + 1] = 0x80 | (total - 2) as u8;
    } else {
        if total < 9 {
            return None;
        }
        out[start + 1] = 0x01;
        out[start + 2..start + 9].copy_from_slice(&((total - 9) as u64).to_be_bytes()[1..]);
    }
    Some(())
}

/// Voids a master element's CRC-32 child once its content changed.
fn void_crc(out: &mut [u8], kids: &[Element]) -> Option<()> {
    for k in kids {
        if k.id == 0xBF {
            void(out, k.start, k.end?)?;
        }
    }
    Some(())
}

fn matroska(b: &[u8]) -> Result<Vec<u8>> {
    const BAD: MetaError = MetaError("invalid_matroska");
    let mut out = b.to_vec();
    let header = element(b, 0)
        .filter(|h| h.end.is_some_and(|e| e <= b.len()))
        .ok_or(BAD)?;
    let seg = element(b, header.end.ok_or(BAD)?).ok_or(BAD)?;
    if seg.id != SEGMENT {
        return Err(BAD);
    }
    let seg_end = seg.end.unwrap_or(b.len()).min(b.len());
    let mut at = seg.data;
    while at < seg_end {
        let Some(e) = element(b, at) else {
            break;
        };
        let end = match e.end {
            Some(end) => end,
            // A live cluster ends where the next top-level element starts.
            None if e.id == CLUSTER => {
                let mut c = e.data;
                while let Some(k) = element(b, c) {
                    if LEVEL1.contains(&k.id) {
                        break;
                    }
                    match k.end {
                        Some(end) => c = end,
                        None => return Ok(out),
                    }
                }
                if c >= seg_end || element(b, c).is_none() {
                    return Ok(out);
                }
                c
            }
            None => return Ok(out),
        };
        // A cut-off recording: nothing after this can be read.
        if end > seg_end {
            return Ok(out);
        }
        match e.id {
            INFO => {
                let kids = children(b, e.data, end).ok_or(BAD)?;
                for k in &kids {
                    let k_end = k.end.ok_or(BAD)?;
                    match k.id {
                        // Title, muxing application, writing application: empty strings.
                        0x7BA9 | 0x4D80 | 0x5741 => out[k.data..k_end].fill(0),
                        0x4461 => void(&mut out, k.start, k_end).ok_or(BAD)?,
                        _ => {}
                    }
                }
                void_crc(&mut out, &kids).ok_or(BAD)?;
            }
            TRACKS => {
                let kids = children(b, e.data, end).ok_or(BAD)?;
                for entry in kids.iter().filter(|k| k.id == 0xAE) {
                    let fields = children(b, entry.data, entry.end.ok_or(BAD)?).ok_or(BAD)?;
                    for f in fields.iter().filter(|f| f.id == 0x536E) {
                        out[f.data..f.end.ok_or(BAD)?].fill(0);
                    }
                }
                void_crc(&mut out, &kids).ok_or(BAD)?;
            }
            TAGS | ATTACHMENTS => void(&mut out, e.start, end).ok_or(BAD)?,
            SEEK_HEAD => {
                let kids = children(b, e.data, end).ok_or(BAD)?;
                let mut changed = false;
                for seek in kids.iter().filter(|k| k.id == 0x4DBB) {
                    let s_end = seek.end.ok_or(BAD)?;
                    let target = children(b, seek.data, s_end)
                        .ok_or(BAD)?
                        .into_iter()
                        .find(|f| f.id == 0x53AB)
                        .and_then(|f| be_n(b, f.data, f.end? - f.data));
                    if matches!(target.map(|t| t as u32), Some(TAGS | ATTACHMENTS)) {
                        void(&mut out, seek.start, s_end).ok_or(BAD)?;
                        changed = true;
                    }
                }
                if changed {
                    void_crc(&mut out, &kids).ok_or(BAD)?;
                }
            }
            _ => {}
        }
        at = end;
    }
    Ok(out)
}

#[cfg(test)]
#[path = "files_tests.rs"]
mod tests;
