//! What Home shows and in which order (docs/specs/home.md). Everything is decided here, on the
//! device, from data it already has; the result and the history never leave it.
pub mod catch_up;
pub mod model;
mod plan;
pub mod time;
mod visitor;

pub use plan::{hide, plan, NEVER};
pub use visitor::visitor;

use anyhow::{Context, Result};

/// `"plan"`, `"visitor"`, `"catch_up"` or `"hide"` with its input as JSON → the result as JSON (the one entry point of
/// the web and Apple bindings).
pub fn call(op: &str, input: &str) -> Result<String> {
    Ok(match op {
        "plan" => serde_json::to_string(&plan(
            &serde_json::from_str(input).context("invalid_home_input")?,
        ))?,
        "visitor" => serde_json::to_string(&visitor(
            &serde_json::from_str(input).context("invalid_home_input")?,
        ))?,
        "catch_up" => {
            let input: model::Input = serde_json::from_str(input).context("invalid_home_input")?;
            let ids: Vec<&str> = catch_up::ranked(&input)
                .iter()
                .map(|p| p.id.as_str())
                .collect();
            serde_json::to_string(&ids)?
        }
        "hide" => {
            let mut input: model::Hide =
                serde_json::from_str(input).context("invalid_home_input")?;
            hide(
                &mut input.history,
                &input.key,
                input.now_ms,
                input.utc_offset,
                input.for_good,
            );
            serde_json::to_string(&input.history)?
        }
        _ => anyhow::bail!("unknown_home_op"),
    })
}

#[cfg(target_arch = "wasm32")]
mod wasm {
    use wasm_bindgen::prelude::*;

    #[wasm_bindgen]
    pub fn home(op: &str, input: &str) -> Result<String, JsValue> {
        super::call(op, input).map_err(|e| JsValue::from_str(&e.to_string()))
    }
}
