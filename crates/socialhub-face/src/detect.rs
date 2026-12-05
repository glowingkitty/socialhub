//! Face detection with five landmarks: YuNet (OpenCV Zoo `face_detection_yunet_2023mar`, MIT,
//! 227 KB), run by the same engine as the face match. The web uses it for every camera frame of
//! the liveness check (in the face worker) and both apps for the picture-to-picture comparison
//! when a verified person changes their private photo. Landmarks come in the order of the
//! alignment template: the eye on the image's left, the other eye, nose tip, the mouth corner on
//! the image's left, the other mouth corner.
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use tract_onnx::prelude::*;

pub const DETECTOR_FILE: &str = "face_detection_yunet_2023mar.onnx";
pub const DETECTOR_SHA256: &str =
    "8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4";
/// The detector's input side; pictures are scaled to fit and padded.
pub const DETECT_SIZE: usize = 320;
/// Faces below this score are dropped (OpenCV's sample uses 0.9 for photos, 0.6 is its default
/// for video; the liveness check needs a face in every pose, so it takes the lower one).
pub const MIN_SCORE: f32 = 0.6;
const NMS_IOU: f32 = 0.3;
const STRIDES: [usize; 3] = [8, 16, 32];

#[derive(Debug, Clone, PartialEq)]
pub struct Face {
    pub score: f32,
    /// x, y, width, height in the picture's pixels.
    pub bbox: [f32; 4],
    pub points: [[f32; 2]; 5],
}

impl Face {
    pub fn json(&self) -> Value {
        json!({"score": self.score, "box": self.bbox, "points": self.points})
    }
}

pub struct Detector {
    model: std::sync::Arc<TypedRunnableModel>,
}

/// Area-average scaling of an RGBA picture to `tw`×`th` (each target pixel averages the source
/// rectangle it covers).
pub fn scale_rgba(rgba: &[u8], w: usize, h: usize, tw: usize, th: usize) -> Vec<u8> {
    let mut out = vec![0u8; tw * th * 4];
    let (sx, sy) = (w as f32 / tw as f32, h as f32 / th as f32);
    for ty in 0..th {
        let y0 = (ty as f32 * sy) as usize;
        let y1 = (((ty + 1) as f32 * sy).ceil() as usize).clamp(y0 + 1, h);
        for tx in 0..tw {
            let x0 = (tx as f32 * sx) as usize;
            let x1 = (((tx + 1) as f32 * sx).ceil() as usize).clamp(x0 + 1, w);
            let mut acc = [0u32; 4];
            for y in y0..y1 {
                for x in x0..x1 {
                    let i = (y * w + x) * 4;
                    for c in 0..4 {
                        acc[c] += rgba[i + c] as u32;
                    }
                }
            }
            let n = ((y1 - y0) * (x1 - x0)) as u32;
            for c in 0..4 {
                out[(ty * tw + tx) * 4 + c] = (acc[c] / n) as u8;
            }
        }
    }
    out
}

fn iou(a: &[f32; 4], b: &[f32; 4]) -> f32 {
    let x0 = a[0].max(b[0]);
    let y0 = a[1].max(b[1]);
    let x1 = (a[0] + a[2]).min(b[0] + b[2]);
    let y1 = (a[1] + a[3]).min(b[1] + b[3]);
    let inter = (x1 - x0).max(0.0) * (y1 - y0).max(0.0);
    let union = a[2] * a[3] + b[2] * b[3] - inter;
    if union <= 0.0 {
        0.0
    } else {
        inter / union
    }
}

/// Greedy non-maximum suppression, best first.
pub fn suppress(mut faces: Vec<Face>) -> Vec<Face> {
    faces.sort_by(|a, b| b.score.total_cmp(&a.score));
    let mut kept: Vec<Face> = Vec::new();
    for f in faces {
        if kept.iter().all(|k| iou(&k.bbox, &f.bbox) <= NMS_IOU) {
            kept.push(f);
        }
        if kept.len() == 20 {
            break;
        }
    }
    kept
}

/// Decode YuNet's twelve outputs (cls, obj, bbox, kps for strides 8, 16, 32), as OpenCV's
/// `FaceDetectorYN` does.
pub fn decode(outputs: &[&[f32]], side: usize) -> Result<Vec<Face>> {
    ensure!(outputs.len() == 12, "face_detector_invalid");
    let mut faces = Vec::new();
    for (i, stride) in STRIDES.iter().enumerate() {
        let cols = side / stride;
        let cells = cols * cols;
        let (cls, obj, bbox, kps) = (outputs[i], outputs[3 + i], outputs[6 + i], outputs[9 + i]);
        ensure!(
            cls.len() == cells
                && obj.len() == cells
                && bbox.len() == cells * 4
                && kps.len() == cells * 10,
            "face_detector_invalid"
        );
        let s = *stride as f32;
        for idx in 0..cells {
            let score = (cls[idx].clamp(0.0, 1.0) * obj[idx].clamp(0.0, 1.0)).sqrt();
            if score < MIN_SCORE {
                continue;
            }
            let (r, c) = ((idx / cols) as f32, (idx % cols) as f32);
            let b = &bbox[idx * 4..idx * 4 + 4];
            let (cx, cy) = ((c + b[0]) * s, (r + b[1]) * s);
            let (w, h) = (b[2].exp() * s, b[3].exp() * s);
            let k = &kps[idx * 10..idx * 10 + 10];
            let mut points = [[0f32; 2]; 5];
            for (n, p) in points.iter_mut().enumerate() {
                *p = [(k[2 * n] + c) * s, (k[2 * n + 1] + r) * s];
            }
            faces.push(Face {
                score,
                bbox: [cx - w / 2.0, cy - h / 2.0, w, h],
                points,
            });
        }
    }
    Ok(suppress(faces))
}

impl Detector {
    /// Load YuNet from its bytes; anything but the pinned file is refused.
    pub fn load(bytes: &[u8]) -> Result<Self> {
        let digest = format!("{:x}", Sha256::digest(bytes));
        ensure!(digest == DETECTOR_SHA256, "face_detector_mismatch");
        // The file records intermediate and output shapes for a 640×640 input; drop them so the
        // shapes follow the 320×320 input.
        let mut proto = tract_onnx::onnx()
            .proto_model_for_read(&mut std::io::Cursor::new(bytes))
            .context("face_detector_invalid")?;
        let graph = proto.graph.as_mut().context("face_detector_invalid")?;
        graph.value_info.clear();
        for o in graph.output.iter_mut() {
            o.r#type = None;
        }
        let model = tract_onnx::onnx()
            .model_for_proto_model(&proto)
            .context("face_detector_invalid")?
            .with_input_fact(0, f32::fact([1, 3, DETECT_SIZE, DETECT_SIZE]).into())?
            .into_optimized()?
            .into_runnable()?;
        Ok(Self { model })
    }

    /// Faces in an RGBA picture of any size, best first, in the picture's coordinates.
    pub fn detect(&self, rgba: &[u8], w: usize, h: usize) -> Result<Vec<Face>> {
        ensure!(w > 0 && h > 0 && rgba.len() == w * h * 4, "invalid_picture");
        let scale = (DETECT_SIZE as f32 / w.max(h) as f32).min(1.0);
        let (tw, th) = (
            ((w as f32 * scale).round() as usize).clamp(1, DETECT_SIZE),
            ((h as f32 * scale).round() as usize).clamp(1, DETECT_SIZE),
        );
        let small;
        let pixels = if (tw, th) == (w, h) {
            rgba
        } else {
            small = scale_rgba(rgba, w, h, tw, th);
            &small
        };
        // Planar BGR, 0–255, zero padding to the square input (OpenCV feeds BGR here).
        let plane = DETECT_SIZE * DETECT_SIZE;
        let mut input = vec![0f32; 3 * plane];
        for y in 0..th {
            for x in 0..tw {
                let i = (y * tw + x) * 4;
                let o = y * DETECT_SIZE + x;
                input[o] = pixels[i + 2] as f32;
                input[plane + o] = pixels[i + 1] as f32;
                input[2 * plane + o] = pixels[i] as f32;
            }
        }
        let t = Tensor::from_shape(&[1, 3, DETECT_SIZE, DETECT_SIZE], &input)?;
        let out = self.model.run(tvec!(t.into()))?;
        let views = out
            .iter()
            .map(|o| o.to_plain_array_view::<f32>())
            .collect::<TractResult<Vec<_>>>()?;
        let slices = views
            .iter()
            .map(|v| v.as_slice().context("face_detector_invalid"))
            .collect::<Result<Vec<_>>>()?;
        let back = (tw as f32 / w as f32).recip();
        Ok(decode(&slices, DETECT_SIZE)?
            .into_iter()
            .map(|f| Face {
                score: f.score,
                bbox: f.bbox.map(|v| v * back),
                points: f.points.map(|[x, y]| [x * back, y * back]),
            })
            .collect())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Twelve empty outputs for a `side` input, with one confident cell at stride 16.
    fn outputs(side: usize) -> Vec<Vec<f32>> {
        let mut out: Vec<Vec<f32>> = Vec::new();
        for kind in 0..4 {
            for stride in STRIDES {
                let cells = (side / stride) * (side / stride);
                let per = [1, 1, 4, 10][kind];
                out.push(vec![0.0; cells * per]);
            }
        }
        out
    }

    #[test]
    fn a_confident_cell_becomes_a_face_in_picture_coordinates() {
        let side = 64;
        let mut o = outputs(side);
        // Stride 16: 4×4 cells; cell (row 1, col 2) = index 6.
        let idx = 6;
        o[1][idx] = 0.9; // cls_16
        o[4][idx] = 0.9; // obj_16
        o[7][idx * 4..idx * 4 + 4].copy_from_slice(&[0.5, 0.5, 1f32.ln(), 2f32.ln()]);
        o[10][idx * 10..idx * 10 + 10]
            .copy_from_slice(&[0.2, 0.3, 0.8, 0.3, 0.5, 0.6, 0.3, 0.9, 0.7, 0.9]);
        let slices: Vec<&[f32]> = o.iter().map(|v| v.as_slice()).collect();
        let faces = decode(&slices, side).unwrap();
        assert_eq!(faces.len(), 1);
        let f = &faces[0];
        assert!((f.score - 0.9).abs() < 1e-5);
        // Centre (2.5, 1.5)·16 = (40, 24), 16×32 px.
        assert_eq!(f.bbox, [32.0, 8.0, 16.0, 32.0]);
        assert_eq!(f.points[0], [(2.0 + 0.2) * 16.0, (1.0 + 0.3) * 16.0]);
        assert_eq!(f.points[4], [(2.0 + 0.7) * 16.0, (1.0 + 0.9) * 16.0]);
    }

    #[test]
    fn weak_cells_are_dropped_and_overlaps_suppressed() {
        let f = |score: f32, x: f32| Face {
            score,
            bbox: [x, 0.0, 10.0, 10.0],
            points: [[0.0; 2]; 5],
        };
        let kept = suppress(vec![f(0.7, 0.0), f(0.9, 1.0), f(0.8, 30.0)]);
        assert_eq!(
            kept.iter().map(|k| k.score).collect::<Vec<_>>(),
            vec![0.9, 0.8]
        );
        let mut o = outputs(32);
        o[0][0] = 0.5;
        o[3][0] = 0.5; // score 0.5 < MIN_SCORE
        let slices: Vec<&[f32]> = o.iter().map(|v| v.as_slice()).collect();
        assert!(decode(&slices, 32).unwrap().is_empty());
        assert!(decode(&slices[..11], 32).is_err());
    }

    #[test]
    fn scaling_averages_the_covered_pixels() {
        let rgba: Vec<u8> = [
            10u8, 20, 30, 255, 30, 40, 50, 255, 50, 60, 70, 255, 70, 80, 90, 255,
        ]
        .to_vec();
        assert_eq!(scale_rgba(&rgba, 2, 2, 1, 1), vec![40, 50, 60, 255]);
        assert_eq!(scale_rgba(&rgba, 2, 2, 2, 2), rgba);
    }

    #[test]
    fn only_the_pinned_detector_loads() {
        assert_eq!(
            Detector::load(b"x").err().unwrap().to_string(),
            "face_detector_mismatch"
        );
    }
}
