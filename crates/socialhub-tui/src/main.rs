//! `socialhub-tui`: the terminal client. `seed` and `bench` build and measure large encrypted
//! datasets on a local development server.
use anyhow::{Context, Result};
use clap::{Parser, Subcommand};
use socialhub_tui::{
    app::Ui,
    demo::Demo,
    runtime::{self, Backend},
    seed,
    theme::{ColorMode, PaletteName, Theme},
    worker,
};
use std::{
    io::{IsTerminal, Read},
    path::PathBuf,
};

fn default_api() -> String {
    std::env::var("SOCIALHUB_API_URL").unwrap_or_else(|_| "http://localhost:8017".into())
}
fn default_session() -> PathBuf {
    std::env::var_os("SOCIALHUB_SESSION")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(".local/client/default.json"))
}

#[derive(Parser)]
#[command(name = "socialhub-tui", about = "SocialHub terminal UI", version)]
struct Args {
    #[command(subcommand)]
    command: Option<Command>,
    #[arg(long, default_value_t = default_api())]
    api_url: String,
    /// Encrypted device journal (shared format with the CLI).
    #[arg(long, default_value_os_t = default_session())]
    session: PathBuf,
    /// terracotta, lagoon or orchid.
    #[arg(long, default_value = "terracotta")]
    palette: String,
    #[arg(long)]
    dark: bool,
    /// Current city for "nearby" grouping.
    #[arg(long, default_value = "Berlin")]
    city: String,
    /// Local time offset from UTC in minutes for time labels.
    #[arg(long, default_value_t = 0, allow_negative_numbers = true)]
    utc_offset: i64,
    /// Feed page size (1–100).
    #[arg(long, default_value_t = 50)]
    page_size: u32,
    /// Open with the debug panel shown.
    #[arg(long)]
    debug: bool,
    /// Offline demo data; no server, no keys.
    #[arg(long)]
    demo: bool,
}

#[derive(Subcommand)]
enum Command {
    /// Create a large encrypted dataset on a LOCAL development server (password from stdin or
    /// SOCIALHUB_SEED_PASSWORD; development only).
    Seed {
        #[arg(long, default_value_t = 1000)]
        contacts: usize,
        /// Extra address-book-only contacts (no SocialHub account).
        #[arg(long, default_value_t = 200)]
        address_book: usize,
        #[arg(long, default_value_t = 5)]
        posts_per_contact: usize,
        /// Every Nth member is a close friend.
        #[arg(long, default_value_t = 8)]
        close_every: usize,
        #[arg(long, default_value_t = 20)]
        rotations: usize,
        #[arg(long, default_value_t = 5)]
        chats: usize,
        #[arg(long, default_value_t = 12)]
        events: usize,
        #[arg(long, default_value_t = 8)]
        threads: usize,
        /// The server's development mailbox directory.
        #[arg(long, default_value = ".local/development-mailbox")]
        mailbox: PathBuf,
        /// Username/email prefix, so several datasets can coexist.
        #[arg(long, default_value = "seed")]
        prefix: String,
    },
    /// Page through the whole feed of a session and print timings as JSON.
    Bench {
        #[arg(long, default_value_t = 100)]
        page_size: u32,
        #[arg(long, default_value_t = 10_000)]
        max_pages: usize,
    },
}

fn secret(name: &str, env: &str) -> Result<String> {
    if let Ok(v) = std::env::var(env) {
        return Ok(v);
    }
    if std::io::stdin().is_terminal() {
        eprint!("{name}: ");
        let mut s = String::new();
        std::io::stdin().read_line(&mut s)?;
        return Ok(s.trim_end_matches(['\n', '\r']).to_string());
    }
    let mut s = String::new();
    std::io::stdin().read_to_string(&mut s)?;
    Ok(s.trim_end_matches(['\n', '\r']).to_string())
}

fn main() -> Result<()> {
    let args = Args::parse();
    match args.command {
        Some(Command::Seed {
            contacts,
            address_book,
            posts_per_contact,
            close_every,
            rotations,
            chats,
            events,
            threads,
            mailbox,
            prefix,
        }) => {
            let password = secret(
                "Password for all seeded accounts",
                "SOCIALHUB_SEED_PASSWORD",
            )?;
            let report = seed::seed(seed::SeedOptions {
                api_url: args.api_url,
                mailbox,
                session: args.session,
                contacts,
                address_book,
                posts_per_contact,
                close_every,
                rotations,
                chats,
                events,
                threads,
                password,
                prefix,
            })?;
            println!("{}", serde_json::to_string_pretty(&report)?);
            return Ok(());
        }
        Some(Command::Bench {
            page_size,
            max_pages,
        }) => {
            let password = secret("Journal password", "SOCIALHUB_SEED_PASSWORD")?;
            let report = seed::bench(&args.session, &password, page_size, max_pages)?;
            println!("{}", serde_json::to_string_pretty(&report)?);
            return Ok(());
        }
        None => {}
    }
    let palette =
        PaletteName::parse(&args.palette).context("palette: terracotta, lagoon or orchid")?;
    let theme = Theme::new(palette, args.dark, ColorMode::detect());
    let mut ui = Ui::new(theme, &args.api_url, &args.city);
    ui.debug = args.debug;
    ui.offset = args.utc_offset * 60;
    let backend = if args.demo {
        Backend::Demo(Box::new(Demo::new(socialhub_tui::model::now_unix())))
    } else {
        Backend::Core(worker::spawn(worker::Config {
            api_url: args.api_url,
            session: args.session,
            page_size: args.page_size.clamp(1, 100),
        }))
    };
    runtime::run(ui, backend)
}
