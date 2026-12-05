//! The compact SFace file the apps download or bundle (docs/specs/profile-verification.md
//! "Models"). The pinned ONNX model is 36.9 MB, almost all of it float weights; the web may load
//! about 10 MB in total for verification, so `face-pack` (src/bin/face-pack.rs) rewrites it once
//! at build time, deterministically:
//!
//! - convolution weights (≥ 4096 values): 8 bits per value, one scale per output channel;
//! - the final projection `pre_fc1_weight` (6.4 M of the 9.7 M weights): 4 bits per value, one
//!   half-precision scale per group of 32 values;
//! - everything else (batch norm, PReLU, biases): unchanged 32-bit floats.
//!
//! The graph itself is the original ONNX graph. Loading turns every weight back into 32-bit
//! floats and builds the same model as before, so the apps run one network on web and Apple;
//! only the weights carry the rounding. `face-pack` reports how far its embeddings drift from
//! the original model's.
use anyhow::{bail, ensure, Context, Result};
use prost::Message;
use tract_onnx::pb::{tensor_proto::DataType, ModelProto, TensorProto};
use tract_onnx::prelude::*;

/// First bytes of a packed model.
pub const MAGIC: &[u8; 8] = b"SHFACE01";
/// Values per 4-bit group.
pub const GROUP: usize = 32;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Scheme {
    F32 = 0,
    Q8 = 1,
    Q4 = 2,
}

fn scheme_for(name: &str, values: usize) -> Scheme {
    if name == "pre_fc1_weight" {
        Scheme::Q4
    } else if name.ends_with("_weight") && values >= 4096 {
        Scheme::Q8
    } else {
        Scheme::F32
    }
}

/// The float values of an initializer (stored as `raw_data` or `float_data`).
fn floats(t: &TensorProto) -> Result<Vec<f32>> {
    ensure!(
        t.data_type == DataType::Float as i32,
        "unsupported tensor type in {}",
        t.name
    );
    if !t.raw_data.is_empty() {
        ensure!(
            t.raw_data.len().is_multiple_of(4),
            "bad raw data in {}",
            t.name
        );
        Ok(t.raw_data
            .as_chunks::<4>()
            .0
            .iter()
            .map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]]))
            .collect())
    } else {
        Ok(t.float_data.clone())
    }
}

/// f32 → IEEE half precision bits (round to nearest); for the non-negative scales only.
pub(crate) fn f16_bits(x: f32) -> u16 {
    if x.is_nan() || x <= 0.0 {
        return 0;
    }
    let b = x.to_bits();
    let exp = ((b >> 23) & 0xff) as i32 - 127 + 15;
    let man = b & 0x7f_ffff;
    if exp >= 31 {
        return 0x7bff; // largest finite half
    }
    if exp <= 0 {
        if exp < -10 {
            return 0;
        }
        let m = (man | 0x80_0000) >> (14 - exp);
        return m as u16;
    }
    let mut h = ((exp as u32) << 10) | (man >> 13);
    if man & 0x1000 != 0 {
        h += 1;
    }
    h as u16
}

pub(crate) fn f16_value(h: u16) -> f32 {
    let e = ((h >> 10) & 0x1f) as i32;
    let m = (h & 0x3ff) as f32;
    let v = if e == 0 {
        m * 2f32.powi(-24)
    } else {
        (1.0 + m / 1024.0) * 2f32.powi(e - 15)
    };
    if h & 0x8000 != 0 {
        -v
    } else {
        v
    }
}

fn max_abs(v: &[f32]) -> f32 {
    v.iter().fold(0f32, |m, x| m.max(x.abs()))
}

fn encode(scheme: Scheme, dims: &[i64], v: &[f32], out: &mut Vec<u8>) -> Result<()> {
    out.push(scheme as u8);
    match scheme {
        Scheme::F32 => {
            for x in v {
                out.extend_from_slice(&x.to_le_bytes());
            }
        }
        Scheme::Q8 => {
            let channels = *dims.first().context("q8 needs dims")? as usize;
            ensure!(
                channels > 0 && v.len().is_multiple_of(channels),
                "bad q8 shape"
            );
            let per = v.len() / channels;
            let scales: Vec<f32> = v.chunks(per).map(|c| max_abs(c) / 127.0).collect();
            for s in &scales {
                out.extend_from_slice(&s.to_le_bytes());
            }
            for (c, s) in v.chunks(per).zip(&scales) {
                for x in c {
                    let q = if *s > 0.0 {
                        (x / s).round().clamp(-127.0, 127.0)
                    } else {
                        0.0
                    };
                    out.push(q as i8 as u8);
                }
            }
        }
        Scheme::Q4 => {
            let mut scales = Vec::new();
            let mut codes = Vec::with_capacity(v.len());
            for g in v.chunks(GROUP) {
                let bits = f16_bits(max_abs(g) / 7.0);
                let s = f16_value(bits);
                scales.push(bits);
                for x in g {
                    let q = if s > 0.0 {
                        (x / s).round().clamp(-7.0, 7.0)
                    } else {
                        0.0
                    };
                    codes.push((q as i8 + 8) as u8);
                }
            }
            for s in scales {
                out.extend_from_slice(&s.to_le_bytes());
            }
            for pair in codes.chunks(2) {
                out.push(pair[0] | (pair.get(1).copied().unwrap_or(8) << 4));
            }
        }
    }
    Ok(())
}

/// Pack an ONNX model (its bytes) into the compact file.
pub fn pack(onnx: &[u8]) -> Result<Vec<u8>> {
    let mut proto = ModelProto::decode(onnx).context("face_model_invalid")?;
    let graph = proto.graph.as_mut().context("face_model_invalid")?;
    let mut data = Vec::new();
    for t in graph.initializer.iter_mut() {
        let v = floats(t)?;
        encode(scheme_for(&t.name, v.len()), &t.dims, &v, &mut data)?;
        t.raw_data.clear();
        t.float_data.clear();
    }
    let graph_bytes = proto.encode_to_vec();
    let mut out = Vec::with_capacity(16 + graph_bytes.len() + data.len());
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(&(graph_bytes.len() as u32).to_le_bytes());
    out.extend_from_slice(&graph_bytes);
    out.extend_from_slice(&data);
    Ok(out)
}

struct Reader<'a> {
    bytes: &'a [u8],
    at: usize,
}
impl<'a> Reader<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8]> {
        let end = self.at.checked_add(n).context("face_model_invalid")?;
        ensure!(end <= self.bytes.len(), "face_model_invalid");
        let s = &self.bytes[self.at..end];
        self.at = end;
        Ok(s)
    }
    fn f32(&mut self) -> Result<f32> {
        let b = self.take(4)?;
        Ok(f32::from_le_bytes([b[0], b[1], b[2], b[3]]))
    }
}

/// The ONNX model of a packed file, with every weight back in 32-bit floats.
pub fn unpack(packed: &[u8]) -> Result<ModelProto> {
    ensure!(
        packed.len() > 12 && &packed[..8] == MAGIC,
        "face_model_invalid"
    );
    let mut r = Reader {
        bytes: packed,
        at: 8,
    };
    let len = u32::from_le_bytes(r.take(4)?.try_into()?) as usize;
    let mut proto = ModelProto::decode(r.take(len)?).context("face_model_invalid")?;
    let graph = proto.graph.as_mut().context("face_model_invalid")?;
    for t in graph.initializer.iter_mut() {
        let n: usize = t.dims.iter().product::<i64>().max(1) as usize;
        let v: Vec<f32> = match r.take(1)?[0] {
            0 => (0..n).map(|_| r.f32()).collect::<Result<_>>()?,
            1 => {
                let channels = *t.dims.first().context("face_model_invalid")? as usize;
                ensure!(
                    channels > 0 && n.is_multiple_of(channels),
                    "face_model_invalid"
                );
                let scales = (0..channels).map(|_| r.f32()).collect::<Result<Vec<_>>>()?;
                let per = n / channels;
                let q = r.take(n)?;
                q.iter()
                    .enumerate()
                    .map(|(i, b)| *b as i8 as f32 * scales[i / per])
                    .collect()
            }
            2 => {
                let groups = n.div_ceil(GROUP);
                let scales: Vec<f32> = r
                    .take(groups * 2)?
                    .as_chunks::<2>()
                    .0
                    .iter()
                    .map(|b| f16_value(u16::from_le_bytes([b[0], b[1]])))
                    .collect();
                let codes = r.take(n.div_ceil(2))?;
                (0..n)
                    .map(|i| {
                        let nibble = (codes[i / 2] >> ((i % 2) * 4)) & 0x0f;
                        (nibble as i8 - 8) as f32 * scales[i / GROUP]
                    })
                    .collect()
            }
            other => bail!("face_model_invalid: scheme {other}"),
        };
        t.raw_data = v.iter().flat_map(|x| x.to_le_bytes()).collect();
    }
    ensure!(r.at == packed.len(), "face_model_invalid");
    Ok(proto)
}

/// The runnable model of a packed file.
pub fn load(packed: &[u8], input: [usize; 4]) -> Result<std::sync::Arc<TypedRunnableModel>> {
    let proto = unpack(packed)?;
    tract_onnx::onnx()
        .model_for_proto_model(&proto)
        .context("face_model_invalid")?
        .with_input_fact(0, f32::fact(input).into())?
        .into_optimized()?
        .into_runnable()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn half_precision_round_trips_scales() {
        for x in [0.0f32, 1e-6, 0.00031, 0.0123, 0.5, 1.0, 3.75, 1000.0] {
            let back = f16_value(f16_bits(x));
            assert!((back - x).abs() <= x * 0.001 + 1e-7, "{x} → {back}");
        }
    }

    fn tensor(name: &str, dims: &[i64], v: &[f32]) -> TensorProto {
        TensorProto {
            name: name.into(),
            dims: dims.to_vec(),
            data_type: DataType::Float as i32,
            raw_data: v.iter().flat_map(|x| x.to_le_bytes()).collect(),
            ..Default::default()
        }
    }

    #[test]
    fn packing_keeps_the_graph_and_bounds_the_rounding() {
        let wave = |n: usize, k: f32| -> Vec<f32> {
            (0..n).map(|i| ((i as f32) * k).sin() * 0.3).collect()
        };
        let small = wave(8, 0.7);
        let conv = wave(64 * 72, 0.13);
        let fc = wave(512 * 70, 0.071);
        let mut proto = ModelProto::default();
        let graph = proto.graph.get_or_insert_with(Default::default);
        graph.name = "g".into();
        graph.initializer = vec![
            tensor("bn_beta", &[8], &small),
            tensor("conv_1_conv2d_weight", &[64, 8, 3, 3], &conv),
            tensor("pre_fc1_weight", &[512, 70], &fc),
        ];
        let packed = pack(&proto.encode_to_vec()).unwrap();
        assert_eq!(&packed[..8], MAGIC);
        // 4 + 1 + 4.5 bits per value instead of 32: well under a third of the float size.
        assert!(packed.len() * 3 < (8 + 64 * 72 + 512 * 70) * 4);
        let back = unpack(&packed).unwrap();
        let g = back.graph.unwrap();
        assert_eq!(g.name, "g");
        let got: Vec<Vec<f32>> = g.initializer.iter().map(|t| floats(t).unwrap()).collect();
        assert_eq!(got[0], small, "small tensors stay exact");
        let err =
            |a: &[f32], b: &[f32]| a.iter().zip(b).fold(0f32, |m, (x, y)| m.max((x - y).abs()));
        assert!(
            err(&got[1], &conv) <= 0.3 / 127.0 * 0.51,
            "8-bit: half a step"
        );
        assert!(err(&got[2], &fc) <= 0.3 / 7.0 * 0.52, "4-bit: half a step");
        // Deterministic: the same input packs to the same bytes.
        assert_eq!(pack(&proto.encode_to_vec()).unwrap(), packed);
    }

    #[test]
    fn truncated_or_foreign_files_are_refused() {
        assert!(unpack(b"SHFACE01").is_err());
        assert!(unpack(b"not a packed model at all").is_err());
        let mut proto = ModelProto::default();
        proto.graph.get_or_insert_with(Default::default).initializer =
            vec![tensor("pre_fc1_weight", &[4, 32], &[0.1; 128])];
        let packed = pack(&proto.encode_to_vec()).unwrap();
        assert!(unpack(&packed[..packed.len() - 1]).is_err());
        let mut longer = packed.clone();
        longer.push(0);
        assert!(unpack(&longer).is_err());
    }
}
