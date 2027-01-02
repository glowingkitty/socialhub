use clap::{Parser, Subcommand};
use socialhub_server::{AppState, Settings};
#[derive(Parser)]
struct Args {
    #[command(subcommand)]
    command: Command,
}
#[derive(Subcommand)]
enum Command {
    /// Internal: transcribe one public post audio clip (WAV on standard input) for the
    /// moderation check, in the worker's bounded child process (audio_moderation.rs).
    #[command(hide = true)]
    TranscribeAudio {
        #[arg(long)]
        model: String,
    },
    /// Resource use of public audio transcription per minute of audio (no content).
    AudioModerationUsage,
    InitDb,
    Migrate,
    /// Write, read back and delete one random object through the server's own object-store adapter
    /// (endpoint, region, addressing, keys and bucket from the environment). Used after a move.
    StorageCheck,
    /// Publish or update sourced public listings from a JSON manifest on standard input.
    CatalogImport,
    /// Import one reviewed photo with attribution and base64-encoded bytes from standard input.
    SpacePhotoImport,
    /// Send one "[Test]" example of every email (made-up data) to the admin's own address
    /// (`SOCIALHUB_ADMIN_EMAIL`), never to anyone else (docs/specs/emails.md).
    EmailSamples {
        /// Only this one, for example `code-signup`.
        #[arg(long)]
        only: Option<String>,
    },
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
    /// Fetch the configured conference schedule feeds (docs/specs/conference-schedules.md): the ones
    /// that are due, or all with --force. The worker does the same on its own.
    ConferenceSync {
        #[arg(long)]
        force: bool,
        /// The folder with the conference configs (default: SOCIALHUB_CONFERENCE_DIR or catalog/conferences).
        #[arg(long)]
        config: Option<std::path::PathBuf>,
        /// Only this conference id.
        #[arg(long)]
        only: Option<String>,
    },
    /// Create or update the Stripe catalog (products, gross prices per plan and interval, the
    /// Customer Portal) idempotently, and check the webhook endpoint (docs/specs/subscriptions.md
    /// "Payments"). Needs SOCIALHUB_STRIPE_SECRET_KEY of the configured SOCIALHUB_STRIPE_MODE.
    /// Prints ids and changes only, never a key or secret.
    BillingSetup {
        /// Only print what would change.
        #[arg(long)]
        dry_run: bool,
        /// Required in live mode, refused in test mode: the mode is always named.
        #[arg(long)]
        live: bool,
        /// Also check that Checkout with Managed Payments works: create one Checkout Session
        /// (no charge, nobody pays) and expire it at once.
        #[arg(long)]
        check_checkout: bool,
        /// The webhook endpoint URL to check, e.g. https://<staging api>/billing/webhook.
        #[arg(long)]
        webhook_url: Option<String>,
        /// Create the endpoint when it is missing; its signing secret goes to --secret-file.
        #[arg(long, requires_all = ["webhook_url", "secret_file"])]
        create_webhook: bool,
        /// A new file (mode 600) for the created endpoint's signing secret; never printed.
        #[arg(long)]
        secret_file: Option<std::path::PathBuf>,
    },
    /// Read encrypted problem reports using operator credentials.
    Diagnostics {
        #[arg(long)]
        operator: Option<String>,
        #[arg(long, conflicts_with = "search")]
        id: Option<String>,
        #[arg(long)]
        search: Option<String>,
        #[arg(long, default_value_t = 20)]
        limit: usize,
        /// Return the selected screenshot as base64 alongside the report.
        #[arg(long, requires = "id")]
        include_screenshot: bool,
    },
    /// Send the "Send test notification" push to every Apple device of an account (operator check
    /// after an APNs change; docs/specs/push-notifications.md). Prints each device's APNs answer.
    PushTest {
        /// Account id.
        account: String,
    },
    /// Aggregate community cloud review usage and cost by UTC day.
    CommunityCloudCosts {
        #[arg(long)]
        community: Option<String>,
        #[arg(long)]
        since: chrono::NaiveDate,
    },
    /// State of the check providers (Sightengine, Jev, CSAM lookups); `--probe` asks them now.
    Providers {
        #[arg(long)]
        probe: bool,
    },
    /// How many guest profiles this server takes (docs/specs/guest-limit-and-numbers.md).
    GuestLimit {
        #[command(subcommand)]
        action: GuestLimit,
    },
    /// The collected totals per day, newest first (no personal data).
    Numbers {
        #[arg(long, default_value_t = 14)]
        days: i64,
    },
    /// Human review of held posts and reports. Every action is written to the moderator audit
    /// log with the operator's name (`--operator` or SOCIALHUB_OPERATOR).
    Moderation {
        /// Who runs this (required; goes into the moderator audit log).
        #[arg(long, global = true)]
        operator: Option<String>,
        #[command(subcommand)]
        action: Review,
    },
    /// Legal operations: legal holds, data requests, removal orders, transparency counts and the
    /// audit log (docs/legal/authorities.md). Audited like `moderation`.
    Legal {
        /// Who runs this (required; goes into the moderator audit log).
        #[arg(long, global = true)]
        operator: Option<String>,
        #[command(subcommand)]
        action: Legal,
    },
    Worker {
        #[arg(long, default_value_t = 5)]
        interval: u64,
    },
}
#[derive(Subcommand)]
enum Review {
    /// Held, pending and restricted posts, open reports and removal requests, as JSON lines.
    /// Priority reports and removal requests (`"priority":true`) come first. Shows report
    /// evidence, so the read is logged.
    Queue,
    /// Decide a post, report or removal request: allow (publish/restore), remove, or dismiss.
    /// The reason is required and logged; for a removal it is also what the author is told, and
    /// a removal request's sender gets the decision by email with it.
    Decide {
        id: String,
        action: String,
        #[arg(long, alias = "note")]
        reason: String,
    },
    /// Suspended accounts and accounts whose public posting is paused.
    Suspended,
    /// One account (id or username): strikes, restrictions and rejected posts (logged).
    Account { account: String },
    /// Decrypt a rejected post's media into a directory for review (delete it afterwards).
    /// Logged with the reason before anything is written.
    RejectedMedia {
        id: String,
        dir: String,
        #[arg(long)]
        reason: String,
    },
    /// Remove a strike (false positive); restrictions it caused are recomputed.
    StrikeRemove {
        strike: String,
        #[arg(long, alias = "note")]
        reason: String,
    },
    /// Re-apply the attempt rule (30 Nov 2026) to strikes from rejected attempts: a single
    /// attempt no longer gives a strike, 3 within 7 days give one, a threat counts at once.
    /// Revokes the strikes that would not count now and prints what changed.
    ReevaluateAttemptStrikes {
        /// Only print what would change.
        #[arg(long)]
        dry_run: bool,
        /// Required unless --dry-run.
        #[arg(long, alias = "note", default_value = "")]
        reason: String,
    },
    /// Lift a suspension and a public-posting pause now.
    Lift {
        account: String,
        #[arg(long, alias = "note")]
        reason: String,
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
        #[arg(long, alias = "note")]
        reason: String,
    },
}
#[derive(Subcommand)]
enum Legal {
    /// Set a legal hold on a named account, only on a valid order (docs/legal/data-requests.md).
    /// Retention keeps the account's existing server data until it ends; nothing new is collected.
    HoldSet {
        account: String,
        /// The order's reference (court, file number, date).
        #[arg(long)]
        order: String,
        /// How long the hold lasts (at most 365; a renewed order sets it again).
        #[arg(long)]
        days: i64,
    },
    /// End a legal hold (the order ended or was withdrawn).
    HoldClear {
        account: String,
        #[arg(long)]
        reason: String,
    },
    /// Active legal holds.
    Holds,
    /// Record a data request from an authority and its outcome (handed_over, nothing_held,
    /// refused). With --export FILE, writes what the server holds for the account to FILE.
    DataRequest {
        account: String,
        /// The court order's reference.
        #[arg(long)]
        order: String,
        #[arg(long)]
        outcome: String,
        #[arg(long)]
        export: Option<String>,
    },
    /// A removal order (TCO, one hour; docs/legal/tco-runbook.md): remove the named posts now,
    /// and with --account suspend that account until a person reviews it and remove all its
    /// public posts.
    RemovalOrder {
        /// The order's reference.
        #[arg(long)]
        order: String,
        /// The competent authority that issued it.
        #[arg(long)]
        issuer: String,
        /// A post or comment id (repeatable).
        #[arg(long = "post")]
        posts: Vec<String>,
        #[arg(long)]
        account: Option<String>,
        /// The authority asked us not to tell the person yet: the author sees a generic reason.
        #[arg(long)]
        confidential: bool,
    },
    /// Yearly counts for the transparency report (no personal data).
    Transparency {
        #[arg(long)]
        year: i32,
        /// JSON instead of text.
        #[arg(long)]
        json: bool,
    },
    /// The moderator audit log, newest first (optionally for one account).
    Audit {
        #[arg(long)]
        account: Option<String>,
        #[arg(long, default_value_t = 100)]
        limit: i64,
    },
}
#[derive(Subcommand)]
enum GuestLimit {
    /// The limit, how many guests there are and how many places are free.
    Show,
    /// Change the limit at once. Logged with the operator's name; existing guests stay.
    Set {
        limit: u32,
        #[arg(long)]
        operator: Option<String>,
        #[arg(long)]
        reason: String,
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
    // The transcription child needs no database or settings.
    if let Command::TranscribeAudio { model } = &args.command {
        return socialhub_server::audio_moderation::transcribe_child(model);
    }
    let settings = Settings::from_env()?;
    if let Some(problem) = socialhub_server::email::optional::problem(&settings) {
        eprintln!("{problem}");
    }
    // The Stripe catalog needs no database.
    if let Command::BillingSetup {
        dry_run,
        live,
        check_checkout,
        webhook_url,
        create_webhook,
        secret_file,
    } = &args.command
    {
        use socialhub_server::billing::stripe::{redact, Mode};
        let mode = settings.stripe_mode;
        anyhow::ensure!(
            *live == (mode == Mode::Live),
            "SOCIALHUB_STRIPE_MODE is {}: pass --live exactly when it is live",
            mode.name()
        );
        // The live switch only gates payments; setting up the catalog needs no switch.
        if let Some(reason) = settings
            .billing_refusal()
            .filter(|r| *r != "live_switch_off")
        {
            anyhow::bail!("billing is refused with these settings: {reason}");
        }
        let key = settings.stripe_secret_key.as_deref().ok_or_else(|| {
            anyhow::anyhow!(
                "SOCIALHUB_STRIPE_SECRET_KEY is not set ({} mode)",
                mode.name()
            )
        })?;
        let stripe = socialhub_server::billing::stripe::Stripe::new(&settings.stripe_api_base, key);
        let options = socialhub_server::billing::setup::Options {
            dry_run: *dry_run,
            mode,
            check_checkout: *check_checkout,
            return_url: settings.web_url().to_owned(),
            webhook_url: webhook_url.clone(),
            create_webhook: *create_webhook,
            secret_file: secret_file.clone(),
        };
        let done = socialhub_server::billing::setup::run(&stripe, &settings.billing, &options)
            .await
            .map_err(|e| anyhow::anyhow!(redact(&e.to_string())))?;
        println!("{}", redact(&done.to_string()));
        return Ok(());
    }
    if matches!(args.command, Command::Serve { .. } | Command::Worker { .. }) {
        socialhub_server::billing::announce(&settings);
    }
    if matches!(args.command, Command::InitDb) {
        anyhow::ensure!(
            settings.development,
            "Use a reviewed migration for production"
        )
    }
    let state = AppState::connect(settings).await?;
    match args.command {
        Command::BillingSetup { .. } => unreachable!("handled above"),
        Command::Diagnostics {
            operator,
            id,
            search,
            limit,
            include_screenshot,
        } => {
            let operator =
                socialhub_server::audit::Operator::from_flag_or_env(operator.as_deref())?;
            socialhub_server::diagnostic_reports::read(
                &state,
                &operator,
                id.as_deref(),
                search.as_deref(),
                limit,
                include_screenshot,
            )
            .await?;
        }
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
        Command::EmailSamples { only } => {
            let sent =
                socialhub_server::email::samples::send_to_admin(&state, only.as_deref()).await?;
            println!("{sent} example emails sent to the admin address");
        }
        Command::StorageCheck => {
            let key = format!("storage-check/{}", uuid::Uuid::new_v4());
            let body = uuid::Uuid::new_v4().as_bytes().repeat(65_536);
            let fail = |step: &str, e: socialhub_server::error::ApiError| {
                anyhow::anyhow!("storage check failed at {step}: {}", e.detail)
            };
            state
                .objects
                .put(&key, &body)
                .await
                .map_err(|e| fail("put", e))?;
            let back = state.objects.get(&key).await.map_err(|e| fail("get", e))?;
            anyhow::ensure!(
                back == body,
                "storage check failed: the object read back differs"
            );
            state
                .objects
                .delete(&key)
                .await
                .map_err(|e| fail("delete", e))?;
            anyhow::ensure!(
                state.objects.get(&key).await.is_err(),
                "storage check failed: the object is still there after delete"
            );
            println!(
                "STORAGE CHECK ok ({} bytes written, read, deleted)",
                body.len()
            )
        }
        Command::CatalogImport => {
            use std::io::Read;
            let mut manifest = Vec::new();
            std::io::stdin().read_to_end(&mut manifest)?;
            let (spaces, events) =
                socialhub_server::community_catalog::import(&state.pool, &manifest).await?;
            println!("Published {spaces} community spaces and {events} community events");
        }
        Command::SpacePhotoImport => {
            use std::io::Read;
            let mut manifest = Vec::new();
            std::io::stdin()
                .take(socialhub_server::space_photos::MAX_IMPORT_BYTES + 1)
                .read_to_end(&mut manifest)?;
            socialhub_server::space_photos::import(&state, &manifest).await?;
            println!("Space photograph imported");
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
        Command::Moderation { operator, action } => {
            use socialhub_server::audit;
            let op = audit::Operator::from_flag_or_env(operator.as_deref())?;
            match action {
                Review::Queue => {
                    for item in audit::queue(&state, &op).await? {
                        println!("{item}");
                    }
                }
                Review::Decide { id, action, reason } => println!(
                    "{}",
                    audit::decide(&state, &op, &id, &action, &reason).await?
                ),
                Review::Suspended => {
                    for item in audit::restricted(&state, &op).await? {
                        println!("{item}");
                    }
                }
                Review::Account { account } => println!(
                    "{}",
                    serde_json::to_string_pretty(&audit::account(&state, &op, &account).await?)?
                ),
                Review::RejectedMedia { id, dir, reason } => {
                    for path in audit::rejected_media(&state, &op, &id, &dir, &reason).await? {
                        println!("{path}");
                    }
                }
                Review::CsamReports => {
                    for item in audit::csam_reports(&state, &op).await? {
                        println!("{item}");
                    }
                }
                Review::CsamReported { id, reference } => println!(
                    "{}",
                    audit::csam_reported(&state, &op, &id, &reference).await?
                ),
                Review::StrikeRemove { strike, reason } => println!(
                    "{}",
                    audit::strike_remove(&state, &op, &strike, &reason).await?
                ),
                Review::ReevaluateAttemptStrikes { dry_run, reason } => {
                    let changes = audit::reevaluate(&state, &op, dry_run, &reason).await?;
                    print!(
                        "{}",
                        socialhub_server::strikes::reevaluation_report(&changes, dry_run)
                    );
                }
                Review::Lift { account, reason } => {
                    println!("{}", audit::lift(&state, &op, &account, &reason).await?)
                }
                Review::Extend {
                    account,
                    days,
                    reason,
                } => println!(
                    "{}",
                    audit::extend(&state, &op, &account, days, &reason).await?
                ),
            }
        }
        Command::Legal { operator, action } => {
            use socialhub_server::{audit, legal};
            let op = audit::Operator::from_flag_or_env(operator.as_deref())?;
            match action {
                Legal::HoldSet {
                    account,
                    order,
                    days,
                } => println!(
                    "{}",
                    legal::hold_set(&state, &op, &account, &order, days).await?
                ),
                Legal::HoldClear { account, reason } => println!(
                    "{}",
                    legal::hold_clear(&state, &op, &account, &reason).await?
                ),
                Legal::Holds => {
                    for item in legal::holds(&state, &op).await? {
                        println!("{item}");
                    }
                }
                Legal::DataRequest {
                    account,
                    order,
                    outcome,
                    export,
                } => println!(
                    "{}",
                    legal::data_request(&state, &op, &order, &account, &outcome, export.as_deref())
                        .await?
                ),
                Legal::RemovalOrder {
                    order,
                    issuer,
                    posts,
                    account,
                    confidential,
                } => println!(
                    "{}",
                    legal::removal_order(
                        &state,
                        &op,
                        &order,
                        &issuer,
                        &posts,
                        account.as_deref(),
                        confidential
                    )
                    .await?
                ),
                Legal::Transparency { year, json } => {
                    let report = legal::transparency(&state, year).await?;
                    if json {
                        println!("{report}");
                    } else {
                        print!("{}", legal::transparency_text(&report));
                    }
                }
                Legal::Audit { account, limit } => {
                    for row in audit::list(&state, account.as_deref(), limit).await? {
                        println!("{row}");
                    }
                }
            }
        }
        Command::ConferenceSync {
            force,
            config,
            only,
        } => {
            let dir = config.unwrap_or_else(socialhub_server::conference_feeds::config_dir);
            let mut configs = socialhub_server::conference_feeds::load_dir(&dir)?;
            if let Some(only) = only {
                configs.retain(|c| c.id == only);
                anyhow::ensure!(
                    !configs.is_empty(),
                    "no conference {only} in {}",
                    dir.display()
                );
            }
            let done = socialhub_server::conference_feeds::run(&state, &configs, force).await?;
            println!(
                "{}",
                serde_json::to_string_pretty(&socialhub_server::conference_feeds::report(&done))?
            );
        }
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
        Command::CommunityCloudCosts { community, since } => {
            for row in
                socialhub_server::community_review::cost_report(&state, community.as_deref(), since)
                    .await?
            {
                println!("{row}");
            }
        }
        Command::GuestLimit { action } => {
            let shown = match action {
                GuestLimit::Show => socialhub_server::guest_limit::show(&state)
                    .await
                    .map_err(|e| anyhow::anyhow!(e.detail))?,
                GuestLimit::Set {
                    limit,
                    operator,
                    reason,
                } => {
                    let op =
                        socialhub_server::audit::Operator::from_flag_or_env(operator.as_deref())?;
                    socialhub_server::guest_limit::set(&state, &op, limit, &reason).await?
                }
            };
            println!("{shown}");
        }
        Command::Numbers { days } => {
            for day in socialhub_server::numbers::days(&state, days)
                .await
                .map_err(|e| anyhow::anyhow!(e.detail))?
            {
                println!("{day}");
            }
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
        Command::AudioModerationUsage => println!(
            "{}",
            socialhub_server::audio_moderation::usage_report(&state)
                .await
                .map_err(|e| anyhow::anyhow!(e.detail))?
        ),
        Command::TranscribeAudio { .. } => unreachable!("handled before connecting"),
        Command::Worker { interval } => {
            // Public post audio: one clip at a time, alongside the maintenance loop.
            tokio::spawn(socialhub_server::audio_moderation::run(state.clone()));
            loop {
                if let Err(e) = socialhub_server::worker::maintain(&state).await {
                    eprintln!("maintenance failed: {}", e.detail)
                }
                // Notice a provider outage without anyone uploading (at most every few hours).
                if let Err(e) = socialhub_server::provider_health::probe(&state, false).await {
                    eprintln!("provider probe failed: {}", e.detail)
                }
                // Yesterday's totals and the operator's warnings (at most once a minute).
                if let Err(e) = socialhub_server::numbers::run(&state).await {
                    eprintln!("numbers: {}", e.detail)
                }
                tokio::time::sleep(std::time::Duration::from_secs(interval)).await;
            }
        }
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
