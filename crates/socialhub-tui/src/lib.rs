//! SocialHub terminal UI. A presentation layer over `socialhub-client-core`: the core owns
//! crypto, sync, grants and pagination; this crate owns layout, keys and the debug panel.
pub mod app;
pub mod demo;
pub mod input;
pub mod model;
pub mod runtime;
pub mod seed;
pub mod theme;
pub mod view;
pub mod worker;

#[cfg(test)]
mod tests;
