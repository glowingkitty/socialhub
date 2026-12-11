//! Chat file cleaning: one generated file per format (no external media), checked for what goes,
//! what stays byte for byte, and that broken input never panics.
use super::*;

fn has(hay: &[u8], needle: &[u8]) -> bool {
    hay.windows(needle.len()).any(|w| w == needle)
}

// ---- PDF ----------------------------------------------------------------------------------

fn pdf_with(extra_trailer: &str, xmp_filter: bool) -> Vec<u8> {
    let xmp = "<?xpacket begin=\"\"?><x:xmpmeta><dc:creator>Marco Example</dc:creator><xmp:CreatorTool>Writer (C:\\Users\\marco)</xmp:CreatorTool></x:xmpmeta><?xpacket end=\"w\"?>";
    let filter = if xmp_filter {
        "/Filter /FlateDecode /DecodeParms << /Predictor 1 >> "
    } else {
        ""
    };
    let content = "BT /F1 12 Tf 72 712 Td (Hello, garden) Tj ET";
    let objects = [
        "<< /Type /Catalog /Pages 2 0 R /Metadata 5 0 R >>".to_string(),
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".to_string(),
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R >>".to_string(),
        format!(
            "<< /Length {} >>\nstream\n{content}\nendstream",
            content.len()
        ),
        format!(
            "<< /Type /Metadata /Subtype /XML {filter}/Length {} >>\nstream\n{xmp}\nendstream",
            xmp.len()
        ),
        "<< /Author (Marco \\(home\\) Example) /Creator <4D6172636F> /Producer (Writer) /CreationDate (D:20261206120000+01'00') /Nested << /A [1 2 (x)] >> >>".to_string(),
    ];
    let mut out = b"%PDF-1.7\n%\xE2\xE3\xCF\xD3\n".to_vec();
    let mut offsets = vec![];
    for (i, body) in objects.iter().enumerate() {
        offsets.push(out.len());
        out.extend_from_slice(format!("{} 0 obj\n{body}\nendobj\n", i + 1).as_bytes());
    }
    let xref = out.len();
    out.extend_from_slice(
        format!("xref\n0 {}\n0000000000 65535 f \n", objects.len() + 1).as_bytes(),
    );
    for o in offsets {
        out.extend_from_slice(format!("{o:010} 00000 n \n").as_bytes());
    }
    out.extend_from_slice(
        format!(
            "trailer\n<< /Size {} /Root 1 0 R /Info 6 0 R{extra_trailer} >>\nstartxref\n{xref}\n%%EOF\n",
            objects.len() + 1
        )
        .as_bytes(),
    );
    out
}

#[test]
fn pdf_loses_its_information_dictionary_and_xmp_and_keeps_every_offset() {
    for filter in [false, true] {
        let original = pdf_with("", filter);
        let c = clean_file(&original);
        assert!(c.removed, "{}", c.format);
        assert_eq!(c.format, "pdf");
        let out = c.bytes;
        assert_eq!(
            out.len(),
            original.len(),
            "nothing moves, the xref stays right"
        );
        for gone in [
            &b"Marco"[..],
            b"4D6172636F",
            b"D:2026",
            b"/Info",
            b"C:\\Users",
            b"FlateDecode",
            b"Predictor",
        ] {
            assert!(!has(&out, gone), "{}", String::from_utf8_lossy(gone));
        }
        // The page content and the structure are untouched.
        assert!(has(&out, b"(Hello, garden) Tj"));
        assert!(has(&out, b"/Type /Metadata /Subtype /XML"));
        assert!(has(&out, b"<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"/>"));
        for (a, b) in original.iter().zip(&out) {
            if a != b {
                assert!(*b == b' ' || b.is_ascii_graphic());
            }
        }
        let differing = original.iter().zip(&out).filter(|(a, b)| a != b).count();
        assert!(differing < 400, "{differing}");
        // Objects still start where the xref says.
        let xref = position(&out, b"xref\n", 0).unwrap();
        let table = String::from_utf8(out[xref..].to_vec()).unwrap();
        for (i, line) in table.lines().skip(3).take(6).enumerate() {
            let at: usize = line[..10].parse().unwrap();
            assert!(out[at..].starts_with(format!("{} 0 obj", i + 1).as_bytes()));
        }
    }
}

#[test]
fn encrypted_pdf_and_unknown_files_are_sent_unchanged() {
    let pdf = pdf_with(" /Encrypt 7 0 R", false);
    let c = clean_file(&pdf);
    assert!(!c.removed);
    assert_eq!(c.bytes, pdf);
    for other in [
        &b"hello, plain text\n"[..],
        b"PK\x03\x04 not really a zip",
        b"",
    ] {
        let c = clean_file(other);
        assert!(!c.removed);
        assert_eq!(c.bytes, other);
    }
    // A camera raw file in an ISO container is not a video: no box is blanked.
    let mut raw = b"\0\0\0\x18ftypcrx \0\0\0\x01crx isom".to_vec();
    raw.extend_from_slice(b"\0\0\0\x10uuid0123456789ab");
    let c = clean_file(&raw);
    assert!(!c.removed);
    assert_eq!(c.bytes, raw);
}

// ---- ZIP (OOXML, OpenDocument) ------------------------------------------------------------

struct Entry<'a> {
    name: &'a str,
    data: &'a [u8],
    /// Compression method written in the headers (the data is copied as is either way).
    method: u16,
    descriptor: bool,
}

fn zip_of(entries: &[Entry]) -> Vec<u8> {
    let mut out = vec![];
    let mut dir = vec![];
    for e in entries {
        let local = out.len() as u32;
        let crc = crc32(e.data);
        let len = e.data.len() as u32;
        let flags: u16 = if e.descriptor { 8 } else { 0 } | 0x0800;
        let (h_crc, h_len) = if e.descriptor { (0, 0) } else { (crc, len) };
        out.extend_from_slice(&[0x50, 0x4B, 3, 4, 20, 0]);
        out.extend_from_slice(&flags.to_le_bytes());
        out.extend_from_slice(&e.method.to_le_bytes());
        out.extend_from_slice(&[0x40, 0x6B, 0x86, 0x5B]); // a 2025 time stamp
        out.extend_from_slice(&h_crc.to_le_bytes());
        out.extend_from_slice(&h_len.to_le_bytes());
        out.extend_from_slice(&h_len.to_le_bytes());
        out.extend_from_slice(&(e.name.len() as u16).to_le_bytes());
        out.extend_from_slice(&5u16.to_le_bytes());
        out.extend_from_slice(e.name.as_bytes());
        out.extend_from_slice(&[0x55, 0x54, 1, 0, 9]); // a timestamp extra field
        out.extend_from_slice(e.data);
        if e.descriptor {
            out.extend_from_slice(&[0x50, 0x4B, 7, 8]);
            out.extend_from_slice(&crc.to_le_bytes());
            out.extend_from_slice(&len.to_le_bytes());
            out.extend_from_slice(&len.to_le_bytes());
        }
        dir.extend_from_slice(&[0x50, 0x4B, 1, 2, 20, 3, 20, 0]);
        dir.extend_from_slice(&flags.to_le_bytes());
        dir.extend_from_slice(&e.method.to_le_bytes());
        dir.extend_from_slice(&[0x40, 0x6B, 0x86, 0x5B]);
        dir.extend_from_slice(&crc.to_le_bytes());
        dir.extend_from_slice(&len.to_le_bytes());
        dir.extend_from_slice(&len.to_le_bytes());
        dir.extend_from_slice(&(e.name.len() as u16).to_le_bytes());
        dir.extend_from_slice(&5u16.to_le_bytes());
        dir.extend_from_slice(&7u16.to_le_bytes());
        dir.extend_from_slice(&[0; 8]);
        dir.extend_from_slice(&local.to_le_bytes());
        dir.extend_from_slice(e.name.as_bytes());
        dir.extend_from_slice(&[0x55, 0x54, 1, 0, 9]);
        dir.extend_from_slice(b"comment");
    }
    let at = out.len() as u32;
    out.extend_from_slice(&dir);
    out.extend_from_slice(&[0x50, 0x4B, 5, 6, 0, 0, 0, 0]);
    out.extend_from_slice(&(entries.len() as u16).to_le_bytes());
    out.extend_from_slice(&(entries.len() as u16).to_le_bytes());
    out.extend_from_slice(&(dir.len() as u32).to_le_bytes());
    out.extend_from_slice(&at.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out
}

/// Every entry's name, method and data, read through the central directory, with the CRCs
/// checked.
fn unzip(b: &[u8]) -> Vec<(String, u16, Vec<u8>)> {
    let z = zip(b).expect("a readable archive");
    z.entries
        .iter()
        .map(|e| {
            let r = &b[e.record..];
            let method = le16(r, 10).unwrap();
            let crc = le32(r, 16).unwrap();
            let size = le32(r, 20).unwrap() as usize;
            let l = e.local;
            assert_eq!(&b[l..l + 4], &[0x50, 0x4B, 3, 4]);
            assert_eq!(le16(b, l + 26).unwrap() as usize, e.name.len());
            let data = l + 30 + e.name.len() + le16(b, l + 28).unwrap() as usize;
            let bytes = b[data..data + size].to_vec();
            assert_eq!(crc32(&bytes), crc, "{}", String::from_utf8_lossy(&e.name));
            (String::from_utf8(e.name.clone()).unwrap(), method, bytes)
        })
        .collect()
}

#[test]
fn office_documents_lose_their_properties_and_keep_every_other_part() {
    let core = br#"<?xml version="1.0"?><cp:coreProperties><dc:creator>Marco Example</dc:creator><cp:lastModifiedBy>Marco</cp:lastModifiedBy><cp:revision>42</cp:revision><dcterms:created>2026-12-06T10:00:00Z</dcterms:created></cp:coreProperties>"#;
    let app = br#"<Properties><Company>Example GmbH</Company><Manager>Anna</Manager><TotalTime>93</TotalTime></Properties>"#;
    let custom = br#"<Properties><property name="ClientName"><vt:lpwstr>Secret client</vt:lpwstr></property></Properties>"#;
    let document =
        b"<w:document><w:body><w:p><w:r><w:t>Hello garden</w:t></w:r></w:p></w:body></w:document>";
    let fake_deflate = [0x8Bu8, 0x00, 0x12, 0xFE, 0x55, 0x01, 0x02, 0x03];
    let docx = zip_of(&[
        Entry {
            name: "[Content_Types].xml",
            data: b"<Types/>",
            method: 0,
            descriptor: false,
        },
        Entry {
            name: "_rels/.rels",
            data: b"<Relationships/>",
            method: 0,
            descriptor: false,
        },
        Entry {
            name: "docProps/core.xml",
            data: core,
            method: 0,
            descriptor: true,
        },
        Entry {
            name: "word/document.xml",
            data: document,
            method: 0,
            descriptor: false,
        },
        Entry {
            name: "docProps/app.xml",
            data: app,
            method: 0,
            descriptor: false,
        },
        Entry {
            name: "word/media/image1.bin",
            data: &fake_deflate,
            method: 8,
            descriptor: true,
        },
        Entry {
            name: "docProps/custom.xml",
            data: custom,
            method: 0,
            descriptor: false,
        },
    ]);
    let c = clean_file(&docx);
    assert!(c.removed);
    assert_eq!(c.format, "ooxml");
    for gone in [
        &b"Marco"[..],
        b"Example GmbH",
        b"Anna",
        b"Secret client",
        b"2026-12-06",
        b"<cp:revision>",
    ] {
        assert!(!has(&c.bytes, gone), "{}", String::from_utf8_lossy(gone));
    }
    let before = unzip(&docx);
    let after = unzip(&c.bytes);
    assert_eq!(
        before.iter().map(|e| &e.0).collect::<Vec<_>>(),
        after.iter().map(|e| &e.0).collect::<Vec<_>>(),
        "same parts, same order"
    );
    for ((name, method, data), (_, m2, d2)) in before.iter().zip(&after) {
        if name.starts_with("docProps/") {
            assert_eq!(*m2, 0, "stored");
            assert!(d2.starts_with(b"<?xml"));
            assert!(!has(d2, b"Marco"));
        } else {
            assert_eq!((method, data), (m2, d2), "{name} is copied byte for byte");
        }
    }
    // Only metadata parts change: the copied local entries are identical.
    let start = |b: &[u8], name: &str| position(b, name.as_bytes(), 0).unwrap();
    let doc_before = start(&docx, "word/document.xml") - 30;
    let doc_after = start(&c.bytes, "word/document.xml") - 30;
    let span = 30 + "word/document.xml".len() + 5 + document.len();
    assert_eq!(
        docx[doc_before..doc_before + span],
        c.bytes[doc_after..doc_after + span]
    );
}

#[test]
fn opendocument_loses_meta_xml_and_keeps_mimetype_first() {
    let meta = br#"<office:document-meta><office:meta><meta:initial-creator>Marco Example</meta:initial-creator><meta:editing-cycles>12</meta:editing-cycles></office:meta></office:document-meta>"#;
    let odt = zip_of(&[
        Entry {
            name: "mimetype",
            data: b"application/vnd.oasis.opendocument.text",
            method: 0,
            descriptor: false,
        },
        Entry {
            name: "content.xml",
            data: b"<office:document-content>Hello</office:document-content>",
            method: 0,
            descriptor: false,
        },
        Entry {
            name: "meta.xml",
            data: meta,
            method: 0,
            descriptor: false,
        },
        Entry {
            name: "META-INF/manifest.xml",
            data: b"<manifest/>",
            method: 0,
            descriptor: false,
        },
    ]);
    let c = clean_file(&odt);
    assert!(c.removed);
    assert_eq!(c.format, "opendocument");
    assert!(!has(&c.bytes, b"Marco"));
    assert!(!has(&c.bytes, b"editing-cycles"));
    assert_eq!(c.bytes[30..38], *b"mimetype");
    let after = unzip(&c.bytes);
    assert_eq!(after[0].2, b"application/vnd.oasis.opendocument.text");
    assert!(after
        .iter()
        .any(|(n, _, d)| n == "meta.xml" && has(d, b"<office:meta/>")));
    // A plain archive is not an office file: unchanged.
    let plain = zip_of(&[Entry {
        name: "notes.txt",
        data: b"hi",
        method: 0,
        descriptor: false,
    }]);
    let c = clean_file(&plain);
    assert!(!c.removed);
    assert_eq!(c.bytes, plain);
    // Encrypted entries: unchanged.
    let mut locked = odt.clone();
    let z = zip(&locked).unwrap();
    for e in &z.entries {
        locked[e.record + 8] |= 1;
    }
    let c = clean_file(&locked);
    assert!(!c.removed);
    assert_eq!(c.bytes, locked);
}

// ---- Audio --------------------------------------------------------------------------------

fn mp3_frames() -> Vec<u8> {
    let mut f = vec![];
    for i in 0..6u8 {
        f.extend_from_slice(&[0xFF, 0xFB, 0x90, 0x64]);
        f.extend((0..413).map(|k| (k as u8).wrapping_mul(i + 3)));
    }
    f
}

#[test]
fn mp3_loses_id3_and_ape_tags() {
    let frames = mp3_frames();
    let mut id3 = b"ID3\x04\x00\x00".to_vec();
    let frame = b"TPE1\0\0\0\x0E\0\0\x03Marco Example\0";
    id3.extend_from_slice(&[0, 0, 0, frame.len() as u8]);
    id3.extend_from_slice(frame);
    let mut file = id3.clone();
    file.extend_from_slice(&frames);
    // APEv2 with header and footer.
    let item = b"\x05\0\0\0\0\0\0\0Album\0Hello";
    let size = (item.len() + 32) as u32;
    for flags in [0xA000_0000u32, 0x8000_0000] {
        file.extend_from_slice(b"APETAGEX");
        file.extend_from_slice(&2000u32.to_le_bytes());
        file.extend_from_slice(&size.to_le_bytes());
        file.extend_from_slice(&1u32.to_le_bytes());
        file.extend_from_slice(&flags.to_le_bytes());
        file.extend_from_slice(&[0; 8]);
        if flags & 0x2000_0000 != 0 {
            file.extend_from_slice(item);
        }
    }
    let mut v1 = b"TAGSong".to_vec();
    v1.resize(33, 0);
    v1.extend_from_slice(b"Marco");
    v1.resize(128, 0);
    file.extend_from_slice(&v1);
    let c = clean_file(&file);
    assert!(c.removed);
    assert_eq!(c.format, "mp3");
    assert_eq!(c.bytes, frames);
    // Without tags: the same bytes.
    assert_eq!(clean_file(&frames).bytes, frames);
}

fn flac_file(blocks: &[(u8, Vec<u8>)], frames: &[u8]) -> Vec<u8> {
    let mut out = b"fLaC".to_vec();
    for (i, (kind, body)) in blocks.iter().enumerate() {
        out.push(kind | if i + 1 == blocks.len() { 0x80 } else { 0 });
        out.extend_from_slice(&(body.len() as u32).to_be_bytes()[1..]);
        out.extend_from_slice(body);
    }
    out.extend_from_slice(frames);
    out
}

#[test]
fn flac_loses_comments_pictures_and_padding() {
    let streaminfo: Vec<u8> = (0..34).collect();
    let seektable = vec![0u8; 18];
    let mut comment = 6u32.to_le_bytes().to_vec();
    comment.extend_from_slice(b"vendor");
    comment.extend_from_slice(&1u32.to_le_bytes());
    comment.extend_from_slice(&18u32.to_le_bytes());
    comment.extend_from_slice(b"ARTIST=Marco Examp");
    let frames = [0xFFu8, 0xF8, 0x69, 0x08, 0x00, 0x11, 0x22, 0x33, 0x44];
    let file = flac_file(
        &[
            (0, streaminfo.clone()),
            (4, comment),
            (3, seektable.clone()),
            (6, b"picture of home".to_vec()),
            (2, b"appl data".to_vec()),
            (1, vec![0; 64]),
        ],
        &frames,
    );
    let c = clean_file(&file);
    assert!(c.removed);
    assert_eq!(
        c.bytes,
        flac_file(&[(0, streaminfo.clone()), (3, seektable)], &frames)
    );
    // ID3 in front of a FLAC file goes too.
    let mut tagged = b"ID3\x03\x00\x00\0\0\0\x04TAG!".to_vec();
    tagged.extend_from_slice(&file);
    assert_eq!(clean_file(&tagged).bytes, c.bytes);
}

/// An Ogg page with the given lacing and data.
fn ogg_page(flags: u8, granule: u64, seq: u32, packets: &[&[u8]], continued_last: bool) -> Vec<u8> {
    let mut lacing = vec![];
    for (i, p) in packets.iter().enumerate() {
        let mut n = p.len();
        while n >= 255 {
            lacing.push(255);
            n -= 255;
        }
        if !(continued_last && i + 1 == packets.len()) {
            lacing.push(n as u8);
        }
    }
    let mut page = b"OggS\0".to_vec();
    page.push(flags);
    page.extend_from_slice(&granule.to_le_bytes());
    page.extend_from_slice(&0x1234_5678u32.to_le_bytes());
    page.extend_from_slice(&seq.to_le_bytes());
    page.extend_from_slice(&[0; 4]);
    page.push(lacing.len() as u8);
    page.extend_from_slice(&lacing);
    for p in packets {
        page.extend_from_slice(p);
    }
    ogg_seal(&mut page);
    page
}

fn ogg_check(b: &[u8]) -> Vec<OggPage> {
    let pages = ogg_pages(b).expect("readable pages");
    for (i, p) in pages.iter().enumerate() {
        assert_eq!(p.seq, i as u32, "consecutive sequence numbers");
        let mut copy = b[p.start..p.end].to_vec();
        let crc = le32(&copy, 22).unwrap();
        ogg_seal(&mut copy);
        assert_eq!(le32(&copy, 22).unwrap(), crc, "page {i} checksum");
    }
    pages
}

#[test]
fn opus_and_vorbis_lose_their_comments_and_keep_the_audio() {
    // Opus: head, a tags packet split over two pages (a large picture comment), then audio.
    let head = b"OpusHead\x01\x02\x38\x01\x80\xBB\0\0\0\0\0".to_vec();
    let mut tags = b"OpusTags".to_vec();
    tags.extend_from_slice(&13u32.to_le_bytes());
    tags.extend_from_slice(b"libopus 1.5.2");
    tags.extend_from_slice(&2u32.to_le_bytes());
    tags.extend_from_slice(&17u32.to_le_bytes());
    tags.extend_from_slice(b"ARTIST=Marco Exam");
    let picture = vec![b'A'; 70_000];
    tags.extend_from_slice(&(picture.len() as u32 + 23).to_le_bytes());
    tags.extend_from_slice(b"METADATA_BLOCK_PICTURE=");
    tags.extend_from_slice(&picture);
    let split = 255 * 200;
    let audio1 = vec![0x11u8; 300];
    let audio2 = vec![0x22u8; 90];
    let mut file = ogg_page(2, 0, 0, &[&head], false);
    file.extend(ogg_page(0, u64::MAX, 1, &[&tags[..split]], true));
    file.extend(ogg_page(1, 0, 2, &[&tags[split..]], false));
    file.extend(ogg_page(0, 960, 3, &[&audio1], false));
    file.extend(ogg_page(4, 1920, 4, &[&audio2], false));
    let c = clean_file(&file);
    assert!(c.removed, "{}", c.format);
    assert_eq!(c.format, "ogg");
    assert!(!has(&c.bytes, b"Marco"));
    assert!(!has(&c.bytes, b"METADATA_BLOCK_PICTURE"));
    assert!(has(&c.bytes, b"libopus 1.5.2"), "the encoder name stays");
    let pages = ogg_check(&c.bytes);
    assert_eq!(pages.len(), 4);
    assert_eq!(c.bytes[..pages[0].end], file[..pages[0].end]);
    let mut tags_clean = b"OpusTags".to_vec();
    tags_clean.extend_from_slice(&13u32.to_le_bytes());
    tags_clean.extend_from_slice(b"libopus 1.5.2");
    tags_clean.extend_from_slice(&0u32.to_le_bytes());
    assert_eq!(&c.bytes[pages[1].data..pages[1].end], &tags_clean[..]);
    assert_eq!(&c.bytes[pages[2].data..pages[2].end], &audio1[..]);
    assert_eq!(le64(&c.bytes, pages[3].start + 6), 1920, "granules stay");
    assert_eq!(c.bytes[pages[3].start + 5], 4, "end of stream stays");
    assert_eq!(&c.bytes[pages[3].data..pages[3].end], &audio2[..]);

    // Vorbis: identification, then comment and setup sharing a page, then audio.
    let id = b"\x01vorbis\0\0\0\0\x02\x44\xAC\0\0\0\0\0\0\0\xEE\x02\0\0\0\0\0\xB8\x01".to_vec();
    let mut comment = b"\x03vorbis".to_vec();
    comment.extend_from_slice(&4u32.to_le_bytes());
    comment.extend_from_slice(b"Xiph");
    comment.extend_from_slice(&1u32.to_le_bytes());
    comment.extend_from_slice(&26u32.to_le_bytes());
    comment.extend_from_slice(b"LOCATION=Kreuzberg, Berlin");
    comment.push(1);
    let setup: Vec<u8> = b"\x05vorbis"
        .iter()
        .copied()
        .chain((0..600).map(|i| i as u8))
        .collect();
    let audio = vec![0x33u8; 200];
    let mut file = ogg_page(2, 0, 0, &[&id], false);
    file.extend(ogg_page(0, 0, 1, &[&comment, &setup], false));
    file.extend(ogg_page(4, 4096, 2, &[&audio], false));
    let c = clean_file(&file);
    assert!(c.removed);
    assert!(!has(&c.bytes, b"Kreuzberg"));
    let pages = ogg_check(&c.bytes);
    assert_eq!(pages.len(), 3);
    assert!(has(&c.bytes, &setup), "the setup header is untouched");
    assert_eq!(&c.bytes[pages[2].data..pages[2].end], &audio[..]);

    // Audio on the header page, or a second stream: unchanged.
    let mut mixed = ogg_page(2, 0, 0, &[&head], false);
    mixed.extend(ogg_page(0, 960, 1, &[&tags[..100], &audio1], false));
    let c = clean_file(&mixed);
    assert!(!c.removed);
    assert_eq!(c.bytes, mixed);
}

fn le64(b: &[u8], at: usize) -> u64 {
    u64::from_le_bytes(b[at..at + 8].try_into().unwrap())
}

#[test]
fn wav_keeps_only_format_and_sound() {
    let chunk = |kind: &[u8; 4], data: &[u8]| {
        let mut c = kind.to_vec();
        c.extend_from_slice(&(data.len() as u32).to_le_bytes());
        c.extend_from_slice(data);
        if data.len() % 2 == 1 {
            c.push(0);
        }
        c
    };
    let fmt = [
        1u8, 0, 1, 0, 0x44, 0xAC, 0, 0, 0x88, 0x58, 1, 0, 2, 0, 16, 0,
    ];
    let samples: Vec<u8> = (0..999).map(|i| (i * 7) as u8).collect();
    let mut body = b"WAVE".to_vec();
    body.extend(chunk(b"bext", b"Marco's recorder, 2026-12-06"));
    body.extend(chunk(b"fmt ", &fmt));
    body.extend(chunk(b"LIST", b"INFOIART\x06\0\0\0Marco\0"));
    body.extend(chunk(b"data", &samples));
    body.extend(chunk(b"id3 ", b"ID3 Marco"));
    let mut file = b"RIFF".to_vec();
    file.extend_from_slice(&(body.len() as u32).to_le_bytes());
    file.extend(body);
    let c = clean_file(&file);
    assert!(c.removed);
    assert!(!has(&c.bytes, b"Marco"));
    let mut expected = b"WAVE".to_vec();
    expected.extend(chunk(b"fmt ", &fmt));
    expected.extend(chunk(b"data", &samples));
    let mut want = b"RIFF".to_vec();
    want.extend_from_slice(&(expected.len() as u32).to_le_bytes());
    want.extend(expected);
    assert_eq!(c.bytes, want);
}

// ---- Matroska / WebM ----------------------------------------------------------------------

fn ebml(id: u32, data: &[u8]) -> Vec<u8> {
    let mut out = id
        .to_be_bytes()
        .iter()
        .copied()
        .skip_while(|&b| b == 0)
        .collect::<Vec<_>>();
    let n = data.len() as u64;
    if n < 127 {
        out.push(0x80 | n as u8);
    } else {
        out.push(0x01);
        out.extend_from_slice(&n.to_be_bytes()[1..]);
    }
    out.extend_from_slice(data);
    out
}
fn cat(parts: &[Vec<u8>]) -> Vec<u8> {
    parts.concat()
}

fn webm(unknown_sizes: bool) -> Vec<u8> {
    let header = ebml(
        0x1A45DFA3,
        &cat(&[ebml(0x4282, b"webm"), ebml(0x4287, &[4])]),
    );
    let seek = |id: u32| {
        ebml(
            0x4DBB,
            &cat(&[ebml(0x53AB, &id.to_be_bytes()), ebml(0x53AC, &[0x10])]),
        )
    };
    let seekhead = ebml(SEEK_HEAD, &cat(&[seek(INFO), seek(TAGS), seek(TRACKS)]));
    let info = ebml(
        INFO,
        &cat(&[
            ebml(0xBF, &[1, 2, 3, 4]),
            ebml(0x2AD7B1, &[0x0F, 0x42, 0x40]),
            ebml(0x7BA9, b"Holiday at Marco's flat"),
            ebml(0x4D80, b"Lavf61.7.100"),
            ebml(0x5741, b"Marco's laptop recorder"),
            ebml(0x4461, &[0, 1, 2, 3, 4, 5, 6, 7]),
            ebml(0x4489, &[0x45, 0, 0, 0]),
        ]),
    );
    let tracks = ebml(
        TRACKS,
        &ebml(
            0xAE,
            &cat(&[
                ebml(0xD7, &[1]),
                ebml(0x83, &[2]),
                ebml(0x536E, b"Marco mic"),
                ebml(0x86, b"A_OPUS"),
            ]),
        ),
    );
    let blocks = cat(&[
        ebml(0xE7, &[0]),
        ebml(0xA3, &[0x81, 0, 0, 0x80, 9, 9, 9, 9]),
    ]);
    let tags = ebml(
        TAGS,
        &ebml(
            0x7373,
            &ebml(
                0x67C8,
                &cat(&[ebml(0x45A3, b"ARTIST"), ebml(0x4487, b"Marco Example")]),
            ),
        ),
    );
    let attachments = ebml(
        ATTACHMENTS,
        &ebml(
            0x61A7,
            &cat(&[ebml(0x466E, b"cover.jpg"), ebml(0x465C, &[0xFF; 300])]),
        ),
    );
    if unknown_sizes {
        // A live recording: segment and clusters without sizes.
        let mut cluster = vec![
            0x1F, 0x43, 0xB6, 0x75, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        ];
        cluster.extend_from_slice(&blocks);
        let body = cat(&[info, tracks, cluster.clone(), cluster]);
        let mut seg = vec![
            0x18, 0x53, 0x80, 0x67, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        ];
        seg.extend(body);
        return cat(&[header, seg]);
    }
    let cluster = ebml(CLUSTER, &blocks);
    cat(&[
        header,
        ebml(
            SEGMENT,
            &cat(&[seekhead, info, tracks, cluster, tags, attachments]),
        ),
    ])
}

/// Every top-level element of the segment, by id, checked to be readable to the end.
fn segment_ids(b: &[u8]) -> Vec<u32> {
    let header = element(b, 0).unwrap();
    let seg = element(b, header.end.unwrap()).unwrap();
    assert_eq!(seg.end, Some(b.len()));
    children(b, seg.data, b.len())
        .unwrap()
        .iter()
        .map(|e| e.id)
        .collect()
}

#[test]
fn webm_loses_titles_tags_and_attachments_in_place() {
    let file = webm(false);
    let c = clean_file(&file);
    assert!(c.removed);
    assert_eq!(c.format, "matroska");
    assert_eq!(
        c.bytes.len(),
        file.len(),
        "nothing moves, seek positions stay right"
    );
    for gone in [&b"Marco"[..], b"Holiday", b"Lavf", b"cover.jpg", b"ARTIST"] {
        assert!(!has(&c.bytes, gone), "{}", String::from_utf8_lossy(gone));
    }
    assert_eq!(
        segment_ids(&c.bytes),
        [SEEK_HEAD, INFO, TRACKS, CLUSTER, 0xEC, 0xEC],
        "tags and attachments became Void elements"
    );
    assert!(has(&c.bytes, b"A_OPUS"));
    assert!(
        has(&c.bytes, &[0xA3, 0x88, 0x81, 0, 0, 0x80, 9, 9, 9, 9]),
        "the audio block stays"
    );
    // The changed Info lost its CRC-32 (now a Void), its timecode scale stayed.
    let seg = element(&c.bytes, element(&c.bytes, 0).unwrap().end.unwrap()).unwrap();
    let top = children(&c.bytes, seg.data, c.bytes.len()).unwrap();
    let info = top.iter().find(|e| e.id == INFO).unwrap();
    let kids = children(&c.bytes, info.data, info.end.unwrap()).unwrap();
    assert_eq!(
        kids.iter().map(|k| k.id).collect::<Vec<_>>(),
        [0xEC, 0x2AD7B1, 0x7BA9, 0x4D80, 0x5741, 0xEC, 0x4489]
    );

    // A browser recording (unknown sizes) is cleaned too.
    let live = webm(true);
    let c = clean_file(&live);
    assert!(c.removed);
    assert_eq!(c.bytes.len(), live.len());
    assert!(!has(&c.bytes, b"Marco"));
    assert_eq!(c.bytes[c.bytes.len() - 20..], live[live.len() - 20..]);
}

// ---- HEIF ---------------------------------------------------------------------------------

fn bmff(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
    let mut out = ((body.len() + 8) as u32).to_be_bytes().to_vec();
    out.extend_from_slice(kind);
    out.extend_from_slice(body);
    out
}

fn infe(id: u16, kind: &[u8; 4], extra: &[u8]) -> Vec<u8> {
    let mut body = vec![2, 0, 0, 0];
    body.extend_from_slice(&id.to_be_bytes());
    body.extend_from_slice(&[0, 0]);
    body.extend_from_slice(kind);
    body.push(0); // empty item name
    body.extend_from_slice(extra);
    bmff(b"infe", &body)
}

/// A HEIC-like file: an image item and an Exif item in `mdat`, an XMP item in `idat`.
fn heic() -> (Vec<u8>, std::ops::Range<usize>, std::ops::Range<usize>) {
    let image: Vec<u8> = (0..200).map(|i| (i * 3) as u8).collect();
    let mut exif = vec![0, 0, 0, 6];
    exif.extend_from_slice(b"Exif\0\0MM\0*\0\0\0\x08GPS 52.5200 N 13.4050 E Marco's iPhone");
    let xmp = b"<x:xmpmeta><exif:GPSLatitude>52,31.2N</exif:GPSLatitude></x:xmpmeta>".to_vec();
    let ftyp = bmff(b"ftyp", b"heic\0\0\0\0mif1heic");
    let build = |mdat_at: u32| {
        let mut iinf = vec![0, 0, 0, 0, 0, 3];
        iinf.extend(infe(1, b"hvc1", b""));
        iinf.extend(infe(2, b"Exif", b""));
        iinf.extend(infe(3, b"mime", b"application/rdf+xml\0"));
        // iloc version 1: offset 4, length 4, base 0, index 0.
        let mut iloc = vec![1, 0, 0, 0, 0x44, 0x00, 0, 3];
        let item = |id: u16, method: u16, off: u32, len: u32| {
            let mut v = id.to_be_bytes().to_vec();
            v.extend_from_slice(&method.to_be_bytes());
            v.extend_from_slice(&[0, 0, 0, 1]);
            v.extend_from_slice(&off.to_be_bytes());
            v.extend_from_slice(&len.to_be_bytes());
            v
        };
        iloc.extend(item(1, 0, mdat_at + 8, image.len() as u32));
        iloc.extend(item(
            2,
            0,
            mdat_at + 8 + image.len() as u32,
            exif.len() as u32,
        ));
        iloc.extend(item(3, 1, 0, xmp.len() as u32));
        let mut meta = vec![0, 0, 0, 0];
        meta.extend(bmff(
            b"hdlr",
            b"\0\0\0\0\0\0\0\0pict\0\0\0\0\0\0\0\0\0\0\0\0\0",
        ));
        meta.extend(bmff(b"iinf", &iinf));
        meta.extend(bmff(b"iloc", &iloc));
        meta.extend(bmff(b"idat", &xmp));
        bmff(b"meta", &meta)
    };
    let meta_len = build(0).len();
    let mdat_at = (ftyp.len() + meta_len) as u32;
    let mut file = cat(&[ftyp, build(mdat_at)]);
    let image_at = file.len() + 8;
    let mut mdat = image.clone();
    mdat.extend_from_slice(&exif);
    file.extend(bmff(b"mdat", &mdat));
    let exif_at = image_at + image.len();
    (
        file,
        image_at..image_at + image.len(),
        exif_at..exif_at + exif.len(),
    )
}

#[test]
fn heic_exif_and_xmp_items_are_emptied_in_place() {
    let (file, image, exif) = heic();
    let c = clean_file(&file);
    assert!(c.removed, "{}", c.format);
    assert_eq!(c.format, "heif");
    assert_eq!(c.bytes.len(), file.len());
    assert_eq!(c.bytes[image.clone()], file[image]);
    assert_eq!(c.bytes[exif.start..exif.start + 18], EMPTY_EXIF);
    assert!(c.bytes[exif.start + 18..exif.end].iter().all(|&b| b == 0));
    for gone in [&b"GPS"[..], b"Marco", b"52,31"] {
        assert!(!has(&c.bytes, gone), "{}", String::from_utf8_lossy(gone));
    }
    assert!(has(&c.bytes, b"application/rdf+xml"));
}

// ---- Photos and videos as files -----------------------------------------------------------

#[test]
fn photos_sent_as_files_lose_exif_like_photos() {
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(image::RgbImage::from_pixel(
        16,
        16,
        image::Rgb([90, 120, 30]),
    ))
    .write_to(&mut out, image::ImageFormat::Jpeg)
    .unwrap();
    let jpeg = out.into_inner();
    let mut app1 = b"Exif\0\0MM\0*\0\0\0\x08GPS Marco".to_vec();
    app1.resize(40, 0);
    let mut file = jpeg[..2].to_vec();
    file.extend_from_slice(&[0xFF, 0xE1]);
    file.extend_from_slice(&((app1.len() + 2) as u16).to_be_bytes());
    file.extend_from_slice(&app1);
    file.extend_from_slice(&jpeg[2..]);
    let c = clean_file(&file);
    assert!(c.removed);
    assert_eq!(c.format, "jpeg");
    assert!(!has(&c.bytes, b"Marco"));
    assert!(image::load_from_memory(&c.bytes).is_ok());
}

// ---- Robustness ---------------------------------------------------------------------------

#[test]
fn broken_files_never_panic_and_are_sent_unchanged_or_cleaned() {
    let (heic, _, _) = heic();
    let ogg_file = {
        let mut f = ogg_page(
            2,
            0,
            0,
            &[b"OpusHead\x01\x02\x38\x01\x80\xBB\0\0\0\0\0"],
            false,
        );
        let mut tags = b"OpusTags".to_vec();
        tags.extend_from_slice(&[3, 0, 0, 0, b'l', b'i', b'b', 0, 0, 0, 0]);
        f.extend(ogg_page(0, 0, 1, &[&tags], false));
        f.extend(ogg_page(4, 960, 2, &[&[1, 2, 3]], false));
        f
    };
    let docx = zip_of(&[
        Entry {
            name: "[Content_Types].xml",
            data: b"<Types/>",
            method: 0,
            descriptor: false,
        },
        Entry {
            name: "docProps/core.xml",
            data: b"<x>Marco</x>",
            method: 0,
            descriptor: true,
        },
    ]);
    let samples = [
        pdf_with("", true),
        docx,
        webm(false),
        webm(true),
        heic,
        ogg_file,
        flac_file(&[(0, vec![0; 34]), (4, vec![1; 10])], &[0xFF, 0xF8]),
        mp3_frames(),
    ];
    for sample in &samples {
        for cut in (0..sample.len()).step_by(7) {
            let c = clean_file(&sample[..cut]);
            if !c.removed {
                assert_eq!(c.bytes, &sample[..cut]);
            }
        }
        for flip in (0..sample.len()).step_by(5) {
            let mut broken = sample.clone();
            broken[flip] ^= 0xA5;
            let c = clean_file(&broken);
            if !c.removed {
                assert_eq!(c.bytes, broken);
            }
        }
    }
}

#[test]
fn public_document_checks_file_type_and_rejects_macro_formats() {
    let package = |types: &'static [u8]| {
        zip_of(&[
            Entry {
                name: "[Content_Types].xml",
                data: types,
                method: 0,
                descriptor: false,
            },
            Entry {
                name: "word/document.xml",
                data: b"<document/>",
                method: 0,
                descriptor: false,
            },
        ])
    };
    let normal = package(b"<Types><Override ContentType='application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml'/></Types>");
    let macro_enabled = package(b"<Types><Override ContentType='application/vnd.ms-word.document.macroEnabled.main+xml'/></Types>");
    assert_eq!(
        public_document_mime("agenda.docx", &normal),
        Some("application/vnd.openxmlformats-officedocument.wordprocessingml.document")
    );
    assert_eq!(public_document_mime("agenda.docm", &normal), None);
    assert_eq!(public_document_mime("agenda.docx", &macro_enabled), None);
    assert_eq!(public_document_mime("agenda.docx", b"unrelated file"), None);
    assert_eq!(
        public_document_mime("agenda.pdf", b"%PDF-1.6"),
        Some("application/pdf")
    );
    assert_eq!(public_document_mime("agenda.txt", b"hello\0world"), None);
}

#[test]
fn document_limits_apply_by_filename_mime_or_detected_type() {
    assert!(is_document("legal.PDF", "", b""));
    assert!(is_document(
        "unknown",
        "application/vnd.ms-excel.sheet.macroenabled.12",
        b""
    ));
    assert!(is_document(
        "unknown",
        "application/octet-stream",
        b"%PDF-1.4"
    ));
    assert!(!is_document("sample.mp4", "video/mp4", b"not a document"));
}
