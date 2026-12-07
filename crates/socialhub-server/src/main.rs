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
    /// Erase a test account (the same full erasure as "Delete account"; docs/specs/test-accounts.md).
    /// Takes a test address (`socialhub-check-…`, `…socialhub-smoke-…` or an example.test/.org/.com
    /// domain) or the id of an account flagged as a test account (guest test identities). Refuses
    /// everything else and the permanent test accounts; never a real person's account.
    EraseTestAccount {
        /// Email address or account id.
        account: String,
        /// Only print which account would be erased.
        #[arg(long)]
        dry_run: bool,
    },
    /// Erase every test account older than the given age, except the permanent ones.
    SweepTestAccounts {
        #[arg(long, default_value_t = socialhub_server::test_accounts::SWEEP_AFTER_HOURS)]
        older_than_hours: i64,
        /// Only print which accounts would be erased.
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
    /// Send the "Send test notification" push to every Apple device of an account (operator check
    /// after an APNs change; docs/specs/push-notifications.md). Prints each device's APNs answer.
    PushTest {
        /// Account id.
        account: String,
    },
    /// State of the check providers (Sightengine, Jev, CSAM lookups); `--probe` asks them now.
    Providers {
        #[arg(long)]
        probe: bool,
    },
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
    /// Held, pending and restricted posts, open reports and removal requests, as JSON lines.
    /// Priority reports and removal requests (`"priority":true`) come first.
    Queue,
    /// Decide a post, report or removal request: allow (publish/restore), remove, or dismiss.
    /// A removal request's sender gets the decision by email, with `--note` as the reason.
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

async fn erase_test_account(state: &AppState, account: &str, dry_run: bool) -> anyhow::Result<()> {
    use socialhub_server::test_accounts::is_permanent;
    let account = account.trim();
    let row: Option<(String, Option<String>, bool)> = if account.contains('@') {
        anyhow::ensure!(
            socialhub_server::directory::synthetic_test_address(account),
            "{account} is not a synthetic test address; refusing to erase it"
        );
        sqlx::query_as("SELECT id, email, synthetic FROM accounts WHERE lower(email)=lower($1)")
            .bind(account)
            .fetch_optional(&state.pool)
            .await?
    } else {
        sqlx::query_as("SELECT id, email, synthetic FROM accounts WHERE id=$1")
            .bind(account)
            .fetch_optional(&state.pool)
            .await?
    };
    let Some((id, email, synthetic)) = row else {
        println!(
            "{}",
            serde_json::json!({"account": account, "kind": "absent"})
        );
        return Ok(());
    };
    anyhow::ensure!(
        synthetic || account.contains('@'),
        "{account} is not flagged as a test account; refusing to erase it"
    );
    anyhow::ensure!(
        !email.as_deref().is_some_and(is_permanent),
        "{account} is a permanent test account (permanent-test-accounts.txt); refusing to erase it"
    );
    if dry_run {
        println!(
            "{}",
            serde_json::json!({"account": account, "id": id, "would_erase": true})
        );
        return Ok(());
    }
    let report = socialhub_server::privacy::erase(state, &id).await?;
    println!(
        "{}",
        serde_json::json!({"account": account, "id": id, "report": report})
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
        Command::EraseTestAccount { account, dry_run } => {
            erase_test_account(&state, &account, dry_run).await?
        }
        Command::SweepTestAccounts {
            older_than_hours,
            dry_run,
        } => {
            let swept =
                socialhub_server::test_accounts::sweep(&state, older_than_hours, 10_000, dry_run)
                    .await
                    .map_err(|e| anyhow::anyhow!(e.detail))?;
            for row in &swept {
                println!("{row}");
            }
            println!(
                "{}",
                serde_json::json!({"swept": swept.len(), "dry_run": dry_run})
            );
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
        Command::PushTest { account } => {
            println!(
                "{}",
                socialhub_server::push_test::operator(&state, &account)
                    .await
                    .map_err(|e| anyhow::anyhow!(e.detail))?
            )
        }
        Command::Providers { probe } => println!(
            "{}",
            if probe {
                socialhub_server::provider_health::probe(&state, true).await
            } else {
                socialhub_server::provider_health::status(&state, true).await
            }
            .map_err(|e| anyhow::anyhow!(e.detail))?
        ),
        Command::Worker { interval } => loop {
            if let Err(e) = socialhub_server::worker::maintain(&state).await {
                eprintln!("maintenance failed: {}", e.detail)
            }
            // Notice a provider outage without anyone uploading (at most every few hours).
            if let Err(e) = socialhub_server::provider_health::probe(&state, false).await {
                eprintln!("provider probe failed: {}", e.detail)
            }
            tokio::time::sleep(std::time::Duration::from_secs(interval)).await;
        },
        Command::Serve { host, port } => {
            eprintln!("{}", socialhub_server::apns::startup_line(&state));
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
