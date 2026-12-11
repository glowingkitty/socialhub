//! Upload limits of the image check (docs/specs/profile-images.md "Upload limits"): no variant
//! larger than the devices make is accepted. Every image is generated here.
mod common;
use common::*;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn png(w: u32, h: u32) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(image::RgbImage::from_pixel(
        w,
        h,
        image::Rgb([90, 150, 210]),
    ))
    .write_to(&mut out, image::ImageFormat::Png)
    .unwrap();
    out.into_inner()
}

#[test]
fn oversized_variants_are_refused_before_decoding() {
    let s = system();
    let mut alice = s.user("alice", true);
    let err = alice
        .set_profile_image_sizes("public", &png(160, 160), &png(1024, 1024), &png(5000, 1000))
        .unwrap_err();
    assert!(err.to_string().contains("image_too_large"), "{err}");
    // A tiny file that claims 20 000 px is refused the same way.
    let err = alice
        .set_profile_image_sizes("public", &png(160, 160), &png(1024, 1024), &png(20_000, 2))
        .unwrap_err();
    assert!(err.to_string().contains("image_too_large"), "{err}");
    // The largest the devices make passes.
    alice
        .set_profile_image_sizes("public", &png(160, 160), &png(1024, 1024), &png(2048, 2048))
        .unwrap();
}
