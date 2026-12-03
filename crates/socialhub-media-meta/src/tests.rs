use super::*;

fn contains(hay: &[u8], needle: &[u8]) -> bool {
    hay.windows(needle.len()).any(|w| w == needle)
}

fn picture(w: u32, h: u32) -> image::RgbaImage {
    image::RgbaImage::from_fn(w, h, |x, y| {
        image::Rgba([(x * 7) as u8, (y * 11) as u8, 90, 255])
    })
}

fn encoded(format: image::ImageFormat) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    let img = image::DynamicImage::ImageRgba8(picture(64, 48));
    let img = if format == image::ImageFormat::Jpeg {
        image::DynamicImage::ImageRgb8(img.to_rgb8())
    } else {
        img
    };
    img.write_to(&mut out, format).unwrap();
    out.into_inner()
}

/// A minimal EXIF block (TIFF, little endian) with a camera make and a GPS latitude.
fn exif() -> Vec<u8> {
    let mut t = b"Exif\0\0II*\0\x08\0\0\0".to_vec();
    // IFD0: 2 entries: Make (ASCII, 8 bytes at offset 38), GPS IFD pointer (offset 46).
    t.extend_from_slice(&2u16.to_le_bytes());
    t.extend_from_slice(&[0x0F, 0x01, 2, 0, 8, 0, 0, 0, 38, 0, 0, 0]);
    t.extend_from_slice(&[0x25, 0x88, 4, 0, 1, 0, 0, 0, 46, 0, 0, 0]);
    t.extend_from_slice(&0u32.to_le_bytes());
    t.extend_from_slice(b"TestCam\0");
    // GPS IFD: GPSLatitudeRef "N".
    t.extend_from_slice(&1u16.to_le_bytes());
    t.extend_from_slice(&[1, 0, 2, 0, 2, 0, 0, 0, b'N', 0, 0, 0]);
    t.extend_from_slice(&0u32.to_le_bytes());
    t
}

fn segment(marker: u8, data: &[u8]) -> Vec<u8> {
    let mut s = vec![0xFF, marker];
    s.extend_from_slice(&((data.len() + 2) as u16).to_be_bytes());
    s.extend_from_slice(data);
    s
}

/// A JPEG as a phone writes it: EXIF with GPS, an XMP packet, an ICC profile and a comment.
fn phone_jpeg() -> Vec<u8> {
    let plain = encoded(image::ImageFormat::Jpeg);
    let mut out = plain[..2].to_vec();
    out.extend(segment(0xE1, &exif()));
    out.extend(segment(
        0xE1,
        &[
            JPEG_XMP,
            b"<x:xmpmeta><photoshop:City>Berlin</photoshop:City></x:xmpmeta>",
        ]
        .concat(),
    ));
    out.extend(segment(0xE2, b"ICC_PROFILE\0\x01\x01Display P3 by Apple"));
    out.extend(segment(0xFE, b"Shot at home"));
    out.extend_from_slice(&plain[2..]);
    out
}

fn pixels(b: &[u8]) -> image::RgbaImage {
    image::load_from_memory(b).unwrap().to_rgba8()
}

#[test]
fn jpeg_loses_exif_gps_xmp_icc_and_comments_but_not_its_picture() {
    let phone = phone_jpeg();
    assert!(contains(&phone, b"TestCam") && contains(&phone, b"Berlin"));
    let clean = clean(&phone, false).unwrap();
    for gone in [
        &b"Exif"[..],
        b"TestCam",
        b"Berlin",
        b"ICC_PROFILE",
        b"Shot at home",
        b"http://ns.adobe.com/xap",
    ] {
        assert!(!contains(&clean, gone), "{}", String::from_utf8_lossy(gone));
    }
    assert_eq!(pixels(&clean), pixels(&phone));
    assert_eq!(digital_source_type(&clean), None);
    assert!(!declares_ai(&clean));
    // Nothing left to remove: cleaning again changes nothing.
    assert_eq!(super::clean(&clean, false).unwrap(), clean);
}

#[test]
fn jpeg_ai_marker_is_one_app1_xmp_packet_and_nothing_else() {
    let marked = clean(&phone_jpeg(), true).unwrap();
    assert!(declares_ai(&marked));
    assert_eq!(
        digital_source_type(&marked).as_deref(),
        Some(AI_SOURCE_TYPE)
    );
    assert_eq!(xmp_packets(&marked).len(), 1);
    assert!(
        !contains(&marked, b"Berlin")
            && !contains(&marked, b"TestCam")
            && !contains(&marked, b"Exif")
    );
    let segments = jpeg_segments(&marked);
    let app: Vec<u8> = segments
        .iter()
        .map(|(m, _)| *m)
        .filter(|m| (0xE0..=0xEF).contains(m))
        .collect();
    assert_eq!(app, vec![0xE0, 0xE1]);
    assert_eq!(pixels(&marked), pixels(&phone_jpeg()));
    // Cleaning without the marker removes it again.
    assert!(!declares_ai(&clean(&marked, false).unwrap()));
}

#[test]
fn jfif_thumbnails_are_dropped() {
    let plain = encoded(image::ImageFormat::Jpeg);
    let segs = jpeg_segments(&plain);
    let (_, jfif) = segs.iter().find(|(m, _)| *m == 0xE0).unwrap();
    let mut with_thumb = jfif[..12].to_vec();
    with_thumb.extend_from_slice(&[1, 1, 1, 2, 3]);
    let start = plain.windows(2).position(|w| w == [0xFF, 0xE0]).unwrap();
    let end = start + 2 + u16::from_be_bytes([plain[start + 2], plain[start + 3]]) as usize;
    let mut file = plain[..start].to_vec();
    file.extend(segment(0xE0, &with_thumb));
    file.extend_from_slice(&plain[end..]);
    let clean = clean(&file, false).unwrap();
    let (_, kept) = jpeg_segments(&clean)
        .into_iter()
        .find(|(m, _)| *m == 0xE0)
        .unwrap();
    assert_eq!(kept.len(), 14);
    assert_eq!(&kept[12..], &[0, 0]);
}

#[test]
fn reader_accepts_attribute_element_and_resource_forms() {
    for packet in [
        format!("<rdf:Description Iptc4xmpExt:DigitalSourceType=\"{AI_SOURCE_TYPE}\"/>"),
        format!("<Iptc4xmpExt:DigitalSourceType>{AI_SOURCE_TYPE}</Iptc4xmpExt:DigitalSourceType>"),
        format!("<Iptc4xmpExt:DigitalSourceType rdf:resource='{AI_SOURCE_TYPE}'/>"),
    ] {
        assert_eq!(
            source_type_in(&packet).as_deref(),
            Some(AI_SOURCE_TYPE),
            "{packet}"
        );
    }
    assert_eq!(source_type_in("<x/>"), None);
}

/// A RIFF/WEBP file from chunks.
fn riff(chunks: &[(&[u8; 4], &[u8])]) -> Vec<u8> {
    let mut body = b"WEBP".to_vec();
    for (kind, data) in chunks {
        body.extend_from_slice(*kind);
        body.extend_from_slice(&(data.len() as u32).to_le_bytes());
        body.extend_from_slice(data);
        if data.len() % 2 == 1 {
            body.push(0);
        }
    }
    let mut out = b"RIFF".to_vec();
    out.extend_from_slice(&(body.len() as u32).to_le_bytes());
    out.extend(body);
    out
}

#[test]
fn webp_loses_exif_xmp_and_icc_and_carries_the_marker_in_an_xmp_chunk() {
    let lossless = encoded(image::ImageFormat::WebP);
    let chunks = riff_chunks(&lossless).unwrap();
    let (_, vp8l) = chunks.iter().find(|(k, _)| k == b"VP8L").unwrap();
    // Extended WebP as an editor writes it: VP8X with ICC, EXIF and XMP flags set.
    let mut x = [0u8; 10];
    x[0] = 0x2C | 0x10;
    x[4..7].copy_from_slice(&63u32.to_le_bytes()[..3]);
    x[7..10].copy_from_slice(&47u32.to_le_bytes()[..3]);
    let phone = riff(&[
        (b"VP8X", &x),
        (b"ICCP", b"Display P3 by Apple"),
        (b"VP8L", vp8l),
        (b"EXIF", &exif()[6..]),
        (
            b"XMP ",
            b"<x:xmpmeta><photoshop:City>Berlin</photoshop:City></x:xmpmeta>",
        ),
    ]);
    let clean = clean(&phone, false).unwrap();
    let kinds: Vec<[u8; 4]> = riff_chunks(&clean)
        .unwrap()
        .iter()
        .map(|(k, _)| *k)
        .collect();
    assert_eq!(kinds, vec![*b"VP8X", *b"VP8L"]);
    assert_eq!(riff_chunks(&clean).unwrap()[0].1[0], 0x10);
    assert!(
        !contains(&clean, b"TestCam")
            && !contains(&clean, b"Berlin")
            && !contains(&clean, b"Display P3")
    );
    assert_eq!(pixels(&clean), pixels(&lossless));
    assert!(!declares_ai(&clean));

    let marked = super::clean(&phone, true).unwrap();
    let chunks = riff_chunks(&marked).unwrap();
    let kinds: Vec<[u8; 4]> = chunks.iter().map(|(k, _)| *k).collect();
    assert_eq!(kinds, vec![*b"VP8X", *b"VP8L", *b"XMP "]);
    assert_eq!(chunks[0].1[0], 0x10 | 0x04);
    assert!(declares_ai(&marked));
    assert_eq!(xmp_packets(&marked).len(), 1);
    assert_eq!(pixels(&marked), pixels(&lossless));
}

#[test]
fn a_simple_webp_gets_a_vp8x_header_for_the_marker() {
    let lossless = encoded(image::ImageFormat::WebP);
    assert!(riff_chunks(&lossless)
        .unwrap()
        .iter()
        .all(|(k, _)| k != b"VP8X"));
    let marked = clean(&lossless, true).unwrap();
    let chunks = riff_chunks(&marked).unwrap();
    assert_eq!(&chunks[0].0, b"VP8X");
    let x = chunks[0].1;
    assert_eq!(x[0] & 0x04, 0x04);
    let w = u32::from_le_bytes([x[4], x[5], x[6], 0]) + 1;
    let h = u32::from_le_bytes([x[7], x[8], x[9], 0]) + 1;
    assert_eq!((w, h), (64, 48));
    assert_eq!(pixels(&marked), pixels(&lossless));
    assert!(declares_ai(&marked));
    // Lossy (VP8) canvas size from the frame header.
    let vp8 = [
        0x50, 0x02, 0x00, 0x9D, 0x01, 0x2A, 0x40, 0x01, 0xF0, 0x00, 0, 0,
    ];
    let (w, h, alpha) = webp_canvas(&[(*b"VP8 ", &vp8[..])]).unwrap();
    assert_eq!((w, h, alpha), (320, 240, false));
}

#[test]
fn png_keeps_picture_and_transparency_and_loses_text_exif_time_and_icc() {
    let plain = encoded(image::ImageFormat::Png);
    let chunks = png_chunks(&plain).unwrap();
    let mut phone = plain[..8].to_vec();
    let write = |out: &mut Vec<u8>, kind: &[u8; 4], data: &[u8]| {
        out.extend_from_slice(&(data.len() as u32).to_be_bytes());
        out.extend_from_slice(kind);
        out.extend_from_slice(data);
        out.extend_from_slice(&crc32(&[kind, data]).to_be_bytes());
    };
    for (kind, data) in &chunks {
        write(&mut phone, kind, data);
        if kind == b"IHDR" {
            write(&mut phone, b"tEXt", b"Author\0Robin");
            write(&mut phone, b"eXIf", &exif()[6..]);
            write(&mut phone, b"tIME", &[7, 234, 5, 4, 10, 0, 0]);
            write(&mut phone, b"iCCP", b"Display P3\0\0xx");
        }
    }
    let clean = clean(&phone, false).unwrap();
    let kinds: Vec<[u8; 4]> = png_chunks(&clean)
        .unwrap()
        .iter()
        .map(|(k, _)| *k)
        .collect();
    assert!(
        kinds
            .iter()
            .all(|k| [b"IHDR", b"IDAT", b"IEND"].contains(&k)),
        "{kinds:?}"
    );
    assert!(!contains(&clean, b"Robin") && !contains(&clean, b"TestCam"));
    assert_eq!(pixels(&clean), pixels(&plain));
    let marked = super::clean(&phone, true).unwrap();
    assert!(declares_ai(&marked));
    assert_eq!(pixels(&marked), pixels(&plain));
}

#[test]
fn gif_loses_comments_and_xmp_but_keeps_looping() {
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgba8(picture(8, 8))
        .write_to(&mut out, image::ImageFormat::Gif)
        .unwrap();
    let plain = out.into_inner();
    // Header, screen descriptor and global table, then our extensions, then the rest.
    let table = if plain[10] & 0x80 != 0 {
        3 << ((plain[10] & 7) + 1)
    } else {
        0
    };
    let head = 13 + table;
    let mut gif = plain[..head].to_vec();
    gif.extend_from_slice(&[0x21, 0xFF, 11]);
    gif.extend_from_slice(b"NETSCAPE2.0");
    gif.extend_from_slice(&[3, 1, 0, 0, 0]);
    gif.extend_from_slice(&[0x21, 0xFE, 12]);
    gif.extend_from_slice(b"Shot at home");
    gif.push(0);
    gif.extend_from_slice(&[0x21, 0xFF, 11]);
    gif.extend_from_slice(b"XMP DataXMP");
    gif.extend_from_slice(&[6]);
    gif.extend_from_slice(b"Berlin");
    gif.push(0);
    gif.extend_from_slice(&plain[head..]);
    let clean = clean(&gif, true).unwrap();
    assert!(
        !contains(&clean, b"Shot at home")
            && !contains(&clean, b"Berlin")
            && !contains(&clean, b"XMP DataXMP")
    );
    assert!(contains(&clean, b"NETSCAPE2.0"));
    assert_eq!(pixels(&clean), pixels(&plain));
}

fn mp4_box(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
    let mut b = ((body.len() + 8) as u32).to_be_bytes().to_vec();
    b.extend_from_slice(kind);
    b.extend_from_slice(body);
    b
}
fn full(kind: &[u8; 4], version: u8, body: &[u8]) -> Vec<u8> {
    mp4_box(kind, &[&[version, 0, 0, 0][..], body].concat())
}
fn hdlr(handler: &[u8; 4], name: &[u8]) -> Vec<u8> {
    full(
        b"hdlr",
        0,
        &[&[0u8; 4][..], handler, &[0u8; 12], name, b"\0"].concat(),
    )
}
fn track(handler: &[u8; 4], name: &[u8], sample: u32, count: u32, offset: u32) -> Vec<u8> {
    let stbl = mp4_box(
        b"stbl",
        &[
            full(
                b"stsz",
                0,
                &[sample.to_be_bytes(), count.to_be_bytes()].concat(),
            ),
            full(
                b"stsc",
                0,
                &[
                    1u32.to_be_bytes(),
                    1u32.to_be_bytes(),
                    count.to_be_bytes(),
                    1u32.to_be_bytes(),
                ]
                .concat(),
            ),
            full(
                b"stco",
                0,
                &[1u32.to_be_bytes(), offset.to_be_bytes()].concat(),
            ),
        ]
        .concat(),
    );
    let mdia = mp4_box(
        b"mdia",
        &[
            full(
                b"mdhd",
                0,
                &[
                    0xE1, 0x23, 0x45, 0x67, 0xE1, 0x23, 0x45, 0x68, 0, 0, 3, 0xE8, 0, 0, 0, 10, 0,
                    0, 0, 0,
                ],
            ),
            hdlr(handler, name),
            mp4_box(b"minf", &stbl),
        ]
        .concat(),
    );
    mp4_box(
        b"trak",
        &[
            full(
                b"tkhd",
                0,
                &[
                    [0xE1, 0x23, 0x45, 0x67, 0xE1, 0x23, 0x45, 0x68].as_slice(),
                    &[0u8; 72],
                ]
                .concat(),
            ),
            mdia,
        ]
        .concat(),
    )
}

/// A phone-like MP4: dated headers, a location and camera in `udta`, an XMP `uuid`, and a timed
/// metadata track whose samples hold a location.
fn phone_mp4() -> Vec<u8> {
    let ftyp = mp4_box(b"ftyp", b"isom\0\0\x02\0isomavc1");
    let video = b"VIDEOFRAMEDATA!!".to_vec();
    let gps = b"+52.5200+013.4050/".to_vec();
    let build = |mdat_at: u32| {
        let mvhd = full(
            b"mvhd",
            0,
            &[
                [0xE1, 0x23, 0x45, 0x67, 0xE1, 0x23, 0x45, 0x68].as_slice(),
                &[0u8; 88],
            ]
            .concat(),
        );
        let xyz = mp4_box(
            b"\xA9xyz",
            &[&[0, 18, 0x15, 0xC7][..], b"+52.5200+013.4050/"].concat(),
        );
        let make = mp4_box(b"\xA9mak", &[&[0, 7, 0x15, 0xC7][..], b"TestCam"].concat());
        let day = mp4_box(
            b"\xA9day",
            &[&[0, 20, 0x15, 0xC7][..], b"2026-05-04T10:00:00Z"].concat(),
        );
        let moov = mp4_box(
            b"moov",
            &[
                mvhd,
                track(
                    b"vide",
                    b"Core Media Video",
                    video.len() as u32,
                    1,
                    mdat_at + 8,
                ),
                track(
                    b"meta",
                    b"Core Media Metadata",
                    gps.len() as u32,
                    1,
                    mdat_at + 8 + video.len() as u32,
                ),
                mp4_box(b"udta", &[xyz, make, day].concat()),
            ]
            .concat(),
        );
        let uuid = mp4_box(
            b"uuid",
            &[&MP4_XMP[..], b"<x:xmpmeta>Berlin</x:xmpmeta>"].concat(),
        );
        [
            ftyp.clone(),
            moov,
            uuid,
            mp4_box(b"mdat", &[video.clone(), gps.clone()].concat()),
        ]
        .concat()
    };
    let probe = build(0);
    let at = probe.len() - (8 + 16 + 18);
    build(at as u32)
}

#[test]
fn mp4_loses_dates_location_camera_xmp_and_metadata_tracks_in_place() {
    let phone = phone_mp4();
    for there in [
        &b"+52.5200"[..],
        b"TestCam",
        b"2026-05-04",
        b"Berlin",
        b"Core Media",
        &[0xE1, 0x23, 0x45, 0x67],
    ] {
        assert!(contains(&phone, there));
    }
    let clean = clean(&phone, false).unwrap();
    assert_eq!(
        clean.len(),
        phone.len(),
        "nothing moves, so sample offsets stay valid"
    );
    for gone in [
        &b"+52.5200"[..],
        b"TestCam",
        b"2026-05-04",
        b"Berlin",
        b"Core Media",
        b"\xA9xyz",
        &[0xE1, 0x23, 0x45, 0x67],
    ] {
        assert!(
            !contains(&clean, gone),
            "{:?}",
            String::from_utf8_lossy(gone)
        );
    }
    // The video's samples are untouched; the remaining track is the video.
    assert!(contains(&clean, b"VIDEOFRAMEDATA!!"));
    let top = boxes(&clean, 0, clean.len()).unwrap();
    let kinds: Vec<[u8; 4]> = top.iter().map(|x| x.kind).collect();
    assert_eq!(kinds, vec![*b"ftyp", *b"moov", *b"free", *b"mdat"]);
    let moov = find(&top, b"moov").unwrap();
    let inner: Vec<[u8; 4]> = boxes(&clean, moov.body, moov.end)
        .unwrap()
        .iter()
        .map(|x| x.kind)
        .collect();
    assert_eq!(inner, vec![*b"mvhd", *b"trak", *b"free", *b"free"]);
    assert_eq!(digital_source_type(&clean), None);

    let marked = super::clean(&phone, true).unwrap();
    assert!(declares_ai(&marked));
    assert_eq!(&marked[..clean.len()], &clean[..]);
    assert_eq!(xmp_packets(&marked).len(), 1);
}

#[test]
fn the_fixture_video_is_cleaned_without_losing_a_frame() {
    let fixture = include_bytes!("../../../frontend/tests/fixtures/video/h264.mp4");
    let clean = clean(fixture, false).unwrap();
    assert_eq!(clean.len(), fixture.len());
    let top = boxes(&clean, 0, clean.len()).unwrap();
    let mdat = find(&top, b"mdat").unwrap();
    assert_eq!(&clean[mdat.start..mdat.end], &fixture[mdat.start..mdat.end]);
    assert!(!contains(&clean, b"Lavf"));
    let moov = find(&top, b"moov").unwrap();
    let mvhd = find(&boxes(&clean, moov.body, moov.end).unwrap(), b"mvhd")
        .map(|x| x.body)
        .unwrap();
    assert_eq!(&clean[mvhd + 4..mvhd + 12], &[0; 8]);
}

#[test]
fn unknown_and_broken_files_are_refused() {
    assert_eq!(
        clean(b"not a picture", false),
        Err(MetaError("unsupported_media_type"))
    );
    assert_eq!(
        clean(b"\0\0\0\x18ftypheic\0\0\0\0heicmif1", false),
        Err(MetaError("unsupported_media_type"))
    );
    assert_eq!(
        clean(&[0x1A, 0x45, 0xDF, 0xA3, 0, 0, 0, 0], false),
        Err(MetaError("unsupported_media_type"))
    );
    let jpeg = phone_jpeg();
    assert!(clean(&jpeg[..jpeg.len() / 2], false).is_err());
    assert!(clean(&phone_mp4()[..60], false).is_err());
}
