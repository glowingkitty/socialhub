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
    /// Manage signup access on this server's database.
    SignupAccess {
        #[command(subcommand)]
        action: Access,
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
}
#[derive(Subcommand)]
enum Access {
    Allow { email: String },
    Remove { email: String },
    List,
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
            sqlx::query("INSERT INTO signup_allowlist (email) VALUES ($1) ON CONFLICT DO NOTHING")
                .bind(&email)
                .execute(&state.pool)
                .await?;
            println!("Allowed {email}");
        }
        Access::Remove { email } => {
            let email = normalize_email(&email)?;
            sqlx::query("DELETE FROM signup_allowlist WHERE email=$1")
                .bind(&email)
                .execute(&state.pool)
                .await?;
            println!("Removed {email}");
        }
        Access::List => {
            let emails: Vec<String> =
                sqlx::query_scalar("SELECT email FROM signup_allowlist ORDER BY email")
                    .fetch_all(&state.pool)
                    .await?;
            for email in emails {
                println!("{email}");
            }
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
        Command::SignupAccess { action } => signup_access(&state, action).await?,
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
