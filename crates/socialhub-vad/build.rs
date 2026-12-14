// With the `embed-model` feature (the Apple core), the pinned model at $SOCIALHUB_VAD_MODEL
// (fetched and SHA-256 checked by apple/scripts/build-core.sh) is compiled in. Without it, or when
// the variable is unset, an empty file stands in and `embedded_model()` is None: the app then sends
// voice messages unshortened instead of failing to build.
use std::{env, fs, path::PathBuf};

fn main() {
    println!("cargo:rerun-if-env-changed=SOCIALHUB_VAD_MODEL");
    let out = PathBuf::from(env::var("OUT_DIR").unwrap()).join("vad-model.onnx");
    let bytes = match (
        env::var_os("CARGO_FEATURE_EMBED_MODEL"),
        env::var("SOCIALHUB_VAD_MODEL"),
    ) {
        (Some(_), Ok(path)) => {
            println!("cargo:rerun-if-changed={path}");
            fs::read(&path).unwrap_or_else(|e| panic!("SOCIALHUB_VAD_MODEL {path}: {e}"))
        }
        _ => Vec::new(),
    };
    fs::write(out, bytes).unwrap();
}
