//! Seed signed posts using an existing E2B development account and device journal.
use anyhow::{ensure, Context, Result};
use socialhub_client_core::native::SessionStore;
use std::io;

fn main() -> Result<()> {
    let session = std::env::var_os("SOCIALHUB_SESSION").context("missing fixture session path")?;
    let journal = SessionStore::new(session).locked()?;
    let password = io::stdin().lines().next().context("missing password")??;
    let mut client = journal.load(&password)?;
    ensure!(
        client.api_url == "http://localhost:5188/api",
        "feed seeding requires the loopback test API"
    );
    for index in 1..=240 {
        client.post(&format!("Seeded feed entry {index:03}"), "met", None)?;
    }
    Ok(())
}
