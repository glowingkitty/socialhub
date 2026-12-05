//! Face alignment: the similarity transform (scale, rotation, shift) that maps five landmarks
//! onto the 112×112 template SFace was trained with (the ArcFace template, as OpenCV's
//! `FaceRecognizerSF.alignCrop`), least squares without reflection. The web's camera frames use
//! the same numbers in `frontend/src/lib/verification/align.ts`; this one serves the
//! picture-to-picture comparison on web and Apple alike.
use anyhow::{ensure, Result};

pub const ALIGN_SIZE: usize = 112;
pub const TEMPLATE: [[f32; 2]; 5] = [
    [38.2946, 51.6963],
    [73.5318, 51.5014],
    [56.0252, 71.7366],
    [41.5493, 92.3655],
    [70.7299, 92.2041],
];

/// `[a, b, c, d, e, f]`: x' = a·x + c·y + e, y' = b·x + d·y + f (canvas `setTransform` order).
pub type Affine = [f32; 6];

pub fn similarity_transform(from: &[[f32; 2]; 5]) -> Result<Affine> {
    let n = 5.0;
    let (mut fx, mut fy, mut tx, mut ty) = (0f32, 0f32, 0f32, 0f32);
    for i in 0..5 {
        fx += from[i][0];
        fy += from[i][1];
        tx += TEMPLATE[i][0];
        ty += TEMPLATE[i][1];
    }
    fx /= n;
    fy /= n;
    tx /= n;
    ty /= n;
    let (mut a, mut b, mut norm) = (0f32, 0f32, 0f32);
    for i in 0..5 {
        let (u, v) = (from[i][0] - fx, from[i][1] - fy);
        let (x, y) = (TEMPLATE[i][0] - tx, TEMPLATE[i][1] - ty);
        a += u * x + v * y;
        b += u * y - v * x;
        norm += u * u + v * v;
    }
    ensure!(norm > 0.0, "degenerate_landmarks");
    let (sc, ss) = (a / norm, b / norm);
    Ok([
        sc,
        ss,
        -ss,
        sc,
        tx - (sc * fx - ss * fy),
        ty - (ss * fx + sc * fy),
    ])
}

pub fn apply(m: &Affine, p: [f32; 2]) -> [f32; 2] {
    [
        m[0] * p[0] + m[2] * p[1] + m[4],
        m[1] * p[0] + m[3] * p[1] + m[5],
    ]
}

/// The aligned face of an RGBA picture (`w`×`h`) as planar RGB floats 0–255, the model's input.
/// Outside the picture is black, as on a canvas.
pub fn aligned_pixels(rgba: &[u8], w: usize, h: usize, points: &[[f32; 2]; 5]) -> Result<Vec<f32>> {
    ensure!(w > 0 && h > 0 && rgba.len() == w * h * 4, "invalid_picture");
    let m = similarity_transform(points)?;
    let det = m[0] * m[3] - m[1] * m[2];
    ensure!(det.abs() > 1e-9, "degenerate_landmarks");
    // Inverse of the linear part.
    let (ia, ib, ic, id) = (m[3] / det, -m[1] / det, -m[2] / det, m[0] / det);
    let plane = ALIGN_SIZE * ALIGN_SIZE;
    let mut out = vec![0f32; 3 * plane];
    let pixel = |x: isize, y: isize, c: usize| -> f32 {
        if x < 0 || y < 0 || x >= w as isize || y >= h as isize {
            0.0
        } else {
            rgba[(y as usize * w + x as usize) * 4 + c] as f32
        }
    };
    for oy in 0..ALIGN_SIZE {
        for ox in 0..ALIGN_SIZE {
            // Sample at the pixel centre.
            let (dx, dy) = (ox as f32 + 0.5 - m[4], oy as f32 + 0.5 - m[5]);
            let sx = ia * dx + ic * dy - 0.5;
            let sy = ib * dx + id * dy - 0.5;
            let (x0, y0) = (sx.floor(), sy.floor());
            let (fx, fy) = (sx - x0, sy - y0);
            let (x0, y0) = (x0 as isize, y0 as isize);
            for c in 0..3 {
                let v = pixel(x0, y0, c) * (1.0 - fx) * (1.0 - fy)
                    + pixel(x0 + 1, y0, c) * fx * (1.0 - fy)
                    + pixel(x0, y0 + 1, c) * (1.0 - fx) * fy
                    + pixel(x0 + 1, y0 + 1, c) * fx * fy;
                out[c * plane + oy * ALIGN_SIZE + ox] = v;
            }
        }
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_template_maps_onto_itself_and_a_scaled_face_onto_the_template() {
        let m = similarity_transform(&TEMPLATE).unwrap();
        for p in TEMPLATE {
            let q = apply(&m, p);
            assert!((q[0] - p[0]).abs() < 1e-3 && (q[1] - p[1]).abs() < 1e-3);
        }
        // The same face twice as large, rotated by 90° and shifted.
        let face = TEMPLATE.map(|[x, y]| [300.0 - 2.0 * y, 40.0 + 2.0 * x]);
        let m = similarity_transform(&face).unwrap();
        for (p, t) in face.iter().zip(TEMPLATE) {
            let q = apply(&m, *p);
            assert!(
                (q[0] - t[0]).abs() < 1e-2 && (q[1] - t[1]).abs() < 1e-2,
                "{q:?} vs {t:?}"
            );
        }
        assert!(similarity_transform(&[[1.0, 1.0]; 5]).is_err());
    }

    #[test]
    fn an_already_aligned_picture_comes_out_unchanged() {
        let rgba: Vec<u8> = (0..ALIGN_SIZE * ALIGN_SIZE)
            .flat_map(|i| [(i % 200) as u8, (i / 112) as u8, 77, 255])
            .collect();
        let out = aligned_pixels(&rgba, ALIGN_SIZE, ALIGN_SIZE, &TEMPLATE).unwrap();
        let plane = ALIGN_SIZE * ALIGN_SIZE;
        for i in [0usize, 5000, 12543] {
            assert!((out[i] - rgba[i * 4] as f32).abs() < 0.6);
            assert!((out[plane + i] - rgba[i * 4 + 1] as f32).abs() < 0.6);
            assert!((out[2 * plane + i] - 77.0).abs() < 0.6);
        }
        assert!(aligned_pixels(&rgba[..10], ALIGN_SIZE, ALIGN_SIZE, &TEMPLATE).is_err());
    }
}
