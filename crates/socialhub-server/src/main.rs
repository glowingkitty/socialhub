use clap::{Parser, Subcommand};
use socialhub_server::{AppState, Settings};
#[derive(Parser)]
struct Args {
    #[command(subcommand)]
    command: Command,
}
#[derive(Subcommand)]
enum Command {
    InitDb,
    Migrate,
    /// Publish or update sourced public listings from a JSON manifest on standard input.
    CatalogImport,
    /// Manage signup access on this server's database.
    SignupAccess {
        #[command(subcommand)]
        action: Access,
    },
    /// Erase a dead synthetic test/check account (the same full erasure as "Delete account") to
    /// free an open-beta slot. Refuses anything but synthetic test addresses (`socialhub-check-…`,
    /// `…socialhub-smoke-…` or an example.test/.org/.com domain); never a real person's account.
    EraseTestAccount {
        email: String,
        /// Only print which account would be erased.
        #[arg(long)]
        dry_run: bool,
    },
    Serve {
        #[arg(long, default_value = "127.0.0.1")]
        host: String,
        #[arg(long, default_value_t = 8017)]
        port: u16,
    },
    Maintain,
    /// Human review of held posts and reports.
    Moderation {
        #[command(subcommand)]
        action: Review,
    },
    Worker {
        #[arg(long, default_value_t = 5)]
        interval: u64,
    },
}
#[derive(Subcommand)]
enum Review {
    /// Held, pending and restricted posts and open reports, as JSON lines.
    Queue,
    /// Decide a post or report: allow (publish/restore), remove, or dismiss a report.
    Decide {
        id: String,
        action: String,
        #[arg(long, default_value = "")]
        note: String,
    },
    /// Suspended accounts and accounts whose public posting is paused.
    Suspended,
    /// One account (id or username): strikes, restrictions and rejected posts.
    Account { account: String },
    /// Decrypt a rejected post's media into a directory for review (delete it afterwards).
    RejectedMedia { id: String, dir: String },
    /// Remove a strike (false positive); restrictions it caused are recomputed.
    StrikeRemove {
        strike: String,
        #[arg(long, default_value = "")]
        note: String,
    },
    /// Re-apply the attempt rule (30 Nov 2026) to strikes from rejected attempts: a single
    /// attempt no longer gives a strike, 3 within 7 days give one, a threat counts at once.
    /// Revokes the strikes that would not count now and prints what changed.
    ReevaluateAttemptStrikes {
        /// Only print what would change.
        #[arg(long)]
        dry_run: bool,
    },
    /// Lift a suspension and a public-posting pause now.
    Lift {
        account: String,
        #[arg(long, default_value = "")]
        note: String,
    },
    /// Known-CSAM matches awaiting or past their report (metadata only; evidence is never shown).
    CsamReports,
    /// Record that a CSAM match was reported to the authority.
    CsamReported {
        id: String,
        #[arg(long)]
        reference: String,
    },
    /// Suspend, or extend a suspension, by a number of days.
    Extend {
        account: String,
        #[arg(long)]
        days: i64,
        #[arg(long, default_value = "")]
        note: String,
    },
}
#[derive(Subcommand)]
enum Access {
    Allow { email: String },
    Remove { email: String },
    List,
    Check { email: String },
}

/// A synthetic test or check address made by this project's own automation.
fn synthetic_test_address(email: &str) -> bool {
    let email = email.trim().to_ascii_lowercase();
    let Some((local, domain)) = email.rsplit_once('@') else {
        return false;
    };
    local.starts_with("socialhub-check-")
        || local.contains("socialhub-smoke-")
        || matches!(domain, "example.test" | "example.org" | "example.com")
}

async fn erase_test_account(state: &AppState, email: &str, dry_run: bool) -> anyhow::Result<()> {
    anyhow::ensure!(
        synthetic_test_address(email),
        "{email} is not a synthetic test address; refusing to erase it"
    );
    let id: Option<String> = sqlx::query_scalar("SELECT id FROM accounts WHERE email=$1")
        .bind(email.trim())
        .fetch_optional(&state.pool)
        .await?;
    let Some(id) = id else {
        println!("{}", serde_json::json!({"email": email, "kind": "absent"}));
        return Ok(());
    };
    if dry_run {
        println!(
            "{}",
            serde_json::json!({"email": email, "id": id, "would_erase": true})
        );
        return Ok(());
    }
    let report = socialhub_server::privacy::erase(state, &id).await?;
    println!(
        "{}",
        serde_json::json!({"email": email, "id": id, "report": report})
    );
    Ok(())
}

async fn signup_access(state: &AppState, action: Access) -> anyhow::Result<()> {
    use socialhub_server::signup_access::normalize_email;

    match action {
        Access::Allow { email } => {
            let email = normalize_email(&email)?;
            if let Some(domain) = &state.settings.signup_email_domain {
                let address: lettre::Address = email.parse()?;
                anyhow::ensure!(address.domain() == domain, "Address must be in {domain}");
            }
            socialhub_server::signup_access::allow(state, &email)
                .await
                .map_err(|e| anyhow::anyhow!(e.detail))?;
            println!("Allowed {email}");
        }
        Access::Remove { email } => {
            let email = normalize_email(&email)?;
            socialhub_server::signup_access::remove(state, &email)
                .await
                .map_err(|e| anyhow::anyhow!(e.detail))?;
            println!("Removed {email}");
        }
        Access::List => {
            // Addresses are stored as keyed hashes only: count them, or check one with `check`.
            let n: i64 = sqlx::query_scalar("SELECT count(*) FROM signup_allowed")
                .fetch_one(&state.pool)
                .await?;
            println!("{n} approved addresses (stored as keyed hashes; use `signup-access check ADDRESS`)");
        }
        Access::Check { email } => {
            let email = normalize_email(&email)?;
            let ok = socialhub_server::signup_access::allowed(state, &email)
                .await
                .map_err(|e| anyhow::anyhow!(e.detail))?;
            println!("{email}: {}", if ok { "approved" } else { "not approved" });
        }
    }
    Ok(())
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let args = Args::parse();
    let settings = Settings::from_env()?;
    if matches!(args.command, Command::InitDb) {
        anyhow::ensure!(
            settings.development,
            "Use a reviewed migration for production"
        )
    }
    let state = AppState::connect(settings).await?;
    match args.command {
        Command::InitDb => {
            state.migrate().await?;
            state
                .objects
                .initialize()
                .await
                .map_err(|e| anyhow::anyhow!(e.detail))?;
            println!("Development schema and bucket initialized")
        }
        Command::Migrate => state.migrate().await?,
        Command::CatalogImport => {
            use std::io::Read;
            let mut manifest = Vec::new();
            std::io::stdin().read_to_end(&mut manifest)?;
            let (spaces, events) =
                socialhub_server::community_catalog::import(&state.pool, &manifest).await?;
            println!("Published {spaces} community spaces and {events} community events");
        }
        Command::SignupAccess { action } => signup_access(&state, action).await?,
        Command::EraseTestAccount { email, dry_run } => {
            erase_test_account(&state, &email, dry_run).await?
        }
        Command::Moderation { action } => match action {
            Review::Queue => {
                for item in socialhub_server::reports::queue(&state).await? {
                    println!("{item}");
                }
            }
            Review::Decide { id, action, note } => println!(
                "{}",
                socialhub_server::reports::decide(&state, &id, &action, &note).await?
            ),
            Review::Suspended => {
                for item in socialhub_server::strikes::restricted(&state).await? {
                    println!("{item}");
                }
            }
            Review::Account { account } => println!(
                "{}",
                serde_json::to_string_pretty(
                    &socialhub_server::strikes::account(&state, &account).await?
                )?
            ),
            Review::RejectedMedia { id, dir } => {
                for path in socialhub_server::strikes::export_media(&state, &id, &dir).await? {
                    println!("{path}");
                }
            }
            Review::CsamReports => {
                for item in socialhub_server::csam::reports(&state).await? {
                    println!("{item}");
                }
            }
            Review::CsamReported { id, reference } => println!(
                "{}",
                socialhub_server::csam::mark_reported(&state, &id, &reference).await?
            ),
            Review::StrikeRemove { strike, note } => println!(
                "{}",
                socialhub_server::strikes::remove_strike(&state, &strike, &note).await?
            ),
            Review::ReevaluateAttemptStrikes { dry_run } => {
                let changes =
                    socialhub_server::strikes::reevaluate_attempt_strikes(&state, dry_run).await?;
                print!(
                    "{}",
                    socialhub_server::strikes::reevaluation_report(&changes, dry_run)
                );
            }
            Review::Lift { account, note } => println!(
                "{}",
                socialhub_server::strikes::lift(&state, &account, &note).await?
            ),
            Review::Extend {
                account,
                days,
                note,
            } => println!(
                "{}",
                socialhub_server::strikes::extend(&state, &account, days, &note).await?
            ),
        },
        Command::Maintain => println!(
            "{}",
            socialhub_server::worker::maintain(&state)
                .await
                .map_err(|e| anyhow::anyhow!(e.detail))?
        ),
        Command::Worker { interval } => loop {
            if let Err(e) = socialhub_server::worker::maintain(&state).await {
                eprintln!("maintenance failed: {}", e.detail)
            }
            tokio::time::sleep(std::time::Duration::from_secs(interval)).await;
        },
        Command::Serve { host, port } => {
            let listener = tokio::net::TcpListener::bind((host.as_str(), port)).await?;
            axum::serve(
                listener,
                socialhub_server::app(state)
                    .into_make_service_with_connect_info::<std::net::SocketAddr>(),
            )
            .with_graceful_shutdown(async {
                tokio::signal::ctrl_c().await.ok();
            })
            .await?;
        }
    }
    Ok(())
}
