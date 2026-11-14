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
    Serve {
        #[arg(long, default_value = "127.0.0.1")]
        host: String,
        #[arg(long, default_value_t = 8017)]
        port: u16,
    },
    Maintain,
    Worker {
        #[arg(long, default_value_t = 5)]
        interval: u64,
    },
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
            axum::serve(listener, socialhub_server::app(state))
                .with_graceful_shutdown(async {
                    tokio::signal::ctrl_c().await.ok();
                })
                .await?;
        }
    }
    Ok(())
}
