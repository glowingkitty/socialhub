use crate::{
    error::{ApiError, Result},
    storage::ObjectStore,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sqlx::{postgres::PgPoolOptions, FromRow, PgPool};
#[derive(Clone, Debug, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub database_url: String,
    pub redis_url: String,
    pub development: bool,
    pub beta_public_media_without_csam: bool,
    pub allow_development_fixtures: bool,
    pub s3_endpoint: String,
    pub s3_access_key: String,
    pub s3_secret_key: String,
    pub s3_bucket: String,
    /// SigV4 region: `garage` for Garage, the location (`fsn1`, `nbg1`, `hel1`) for Hetzner.
    pub s3_region: String,
    /// `path` (default) or `virtual` (bucket in the host name).
    pub s3_addressing: String,
    pub rp_id: String,
    pub origin: String,
    pub cors_origins: Vec<String>,
    pub smtp_host: Option<String>,
    pub smtp_port: u16,
    pub smtp_user: Option<String>,
    pub smtp_password: Option<String>,
    pub brevo_api_key: Option<String>,
    pub smtp_from: String,
    /// `starttls` (default, port 587) or `tls` (implicit TLS, port 465).
    pub smtp_tls: String,
    pub signup_email_domain: Option<String>,
    pub signup_email_allowlist: bool,
    /// Open beta (owner decision, 29 Nov 2026): at most this many email accounts in total
    /// (`SOCIALHUB_SIGNUP_CAP`; unset: no cap). Existing accounts can always log in.
    pub signup_cap: Option<u64>,
    pub authenticator_key: Option<String>,
    /// Secret for keyed hashes (HMAC-SHA256) of emails, IP addresses and the social graph's
    /// followers (`SOCIALHUB_IDENTIFIER_KEY`, from Vault; at least 32 characters). Without it a
    /// database copy could be matched against known emails or ids by hashing them.
    pub identifier_key: Option<String>,
    /// Keys for the tags that make chat reports provable (`SOCIALHUB_FRANKING_KEYS`,
    /// `id:secret` pairs, franking.rs). Unset: one derived from the identifier key.
    pub franking_keys: Option<String>,
    /// Dedicated private Discord webhook for content-free problem-report alerts.
    pub diagnostic_discord_webhook: Option<String>,
    pub catalog_removal_discord_webhook: Option<String>,
    /// Private Discord webhook for the operator's numbers and warnings (totals only).
    pub numbers_discord_webhook: Option<String>,
    /// Costs, warning levels and the reports switch (`SOCIALHUB_NUMBERS` JSON; numbers.rs).
    pub numbers: crate::numbers::NumbersSettings,
    /// Hex-encoded 32-byte VOPRF seed. The evaluator is unavailable when unset.
    pub contact_discovery_seed: Option<String>,
    /// Development snapshot of boxed contacts and a separate blind permit seed.
    pub contact_discovery_snapshot: Option<String>,
    pub contact_discovery_permit_seed: Option<String>,
    /// Product name used in emails; the final name is not chosen yet.
    pub product_name: String,
    /// Web app origin that shows pairing/connection links; defaults to `origin`.
    pub web_url: Option<String>,
    /// Where the unsubscribe links in emails lead (`SOCIALHUB_EMAIL_LINKS_URL`): this server's own
    /// public address with its path, so the link's token doesn't pass through the web app's host.
    /// Without it (outside development) optional emails aren't sent: nobody could unsubscribe.
    pub email_links_url: Option<String>,
    pub anonymous_pow_bits: u8,
    /// Shared secret that test runs send as `X-SocialHub-Test-Account: <secret>`
    /// (`SOCIALHUB_TEST_ACCOUNT_SECRET`, Vault `test_account_secret`; docs/specs/test-accounts.md).
    /// Outside development the header is ignored without it: anyone could otherwise mint hidden
    /// accounts that erase themselves (with their strikes and reports) a day later.
    pub test_account_secret: Option<String>,
    /// Rate limits and payload caps (`SOCIALHUB_LIMITS` as JSON overrides them).
    pub limits: crate::limits::Limits,
    /// Public-post and report checks (`SOCIALHUB_MODERATION` as JSON; API keys separately).
    pub moderation: crate::moderation::ModerationSettings,
    pub community_cloud_review: bool,
    /// AI-generated media labels for public posts (`SOCIALHUB_AI_DETECTION` JSON).
    pub ai_detection: crate::ai_detect::AiDetectionSettings,
    /// Known-CSAM hash matching and review priority (`SOCIALHUB_CSAM` JSON).
    pub csam: crate::csam::CsamSettings,
    /// Telegram Bot API token for the sticker pack import (`SOCIALHUB_TELEGRAM_BOT_TOKEN`, from
    /// Vault `telegram_bot_token`). Without it the import answers 503 `telegram_import_unavailable`.
    pub telegram_bot_token: Option<String>,
    /// Bot API base URL (`SOCIALHUB_TELEGRAM_API_BASE`); tests point it at a local mock.
    pub telegram_api_base: String,
    /// Buffer's GraphQL API and upload service for cross-posting (`SOCIALHUB_BUFFER_API_URL`,
    /// `SOCIALHUB_BUFFER_UPLOAD_URL`); tests point them at a local mock. No key here: each
    /// author's device sends its own (crosspost.rs).
    pub buffer_api_url: String,
    pub buffer_upload_url: String,
    /// Longest wait for one request to Buffer.
    pub crosspost_timeout: std::time::Duration,
    /// How long a cross-post request waits for the result before it answers with "sending".
    /// Must stay below the native apps' request limit of 30 seconds.
    pub crosspost_answer: std::time::Duration,
    /// Calls: TURN and STUN URLs, credential lifetime, APNs topic (`SOCIALHUB_CALLS` JSON).
    pub calls: crate::calls::CallSettings,
    /// coturn `static-auth-secret` for TURN REST credentials (`SOCIALHUB_TURN_SECRET`, Vault).
    pub turn_secret: Option<String>,
    /// APNs token auth for VoIP pushes: the `.p8` key (PEM), its key id and the team id.
    pub apns_key: Option<String>,
    pub apns_key_id: Option<String>,
    pub apns_team_id: Option<String>,
    /// Device-owned history, migration phase 2 (`SOCIALHUB_CHAT_RELAY_EARLY_DELETE`): end the
    /// server's copy of a packet once every eligible device acknowledged it and each recipient
    /// has an acknowledged native copy; reads are then device-scoped. Off by default: phase 1 only collects coverage while the
    /// legacy reads keep working (docs/specs/chat-history.md "Migration").
    pub chat_relay_early_delete: bool,
    /// Without a paid plan an account is used on one device, the others are paused
    /// (`SOCIALHUB_FREE_ONE_DEVICE`, Guest and Plus). Off by default.
    pub free_one_device: bool,
    /// Tests only: an APNs stand-in base URL (`SOCIALHUB_APNS_URL`); unset means Apple's hosts.
    pub apns_url: Option<String>,
    /// Paid plans: catalog and Checkout options (`SOCIALHUB_BILLING` JSON).
    pub billing: crate::billing::BillingSettings,
    /// Stripe keys (staging: Vault; production: `app-secret set` on the VM). Without the secret
    /// key and the webhook secret, payments are unavailable (503 `billing_unavailable`). Their
    /// `Debug` is redacted.
    pub stripe_secret_key: Option<crate::billing::stripe::Secret>,
    pub stripe_publishable_key: Option<crate::billing::stripe::Secret>,
    pub stripe_webhook_secret: Option<crate::billing::stripe::Secret>,
    /// `SOCIALHUB_STRIPE_MODE`: `test` (default; sandbox keys only) or `live` (production only,
    /// fixed in infra/hetzner/compose.yaml). Keys of the other mode turn billing off.
    pub stripe_mode: crate::billing::stripe::Mode,
    /// `SOCIALHUB_STRIPE_LIVE_ENABLED`: the owner's switch for live payments. Off by default:
    /// in live mode billing stays unavailable until it is on.
    pub stripe_live_enabled: bool,
    /// Stripe's API base (`SOCIALHUB_STRIPE_API_BASE`); tests point it at a local stand-in.
    pub stripe_api_base: String,
    /// App Store Server API key (In-App Purchase) from Vault (`apple_iap_key_id`,
    /// `apple_iap_issuer_id`, `apple_iap_private_key`: the `.p8` as PEM or base64). Optional:
    /// without it, signed transactions are still verified against Apple's root certificate.
    pub apple_iap_key_id: Option<String>,
    pub apple_iap_issuer_id: Option<String>,
    pub apple_iap_private_key: Option<String>,
    /// The App Store Server API (tests point it at a stand-in; development only).
    pub apple_iap_api_base: Option<String>,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            database_url:
                "postgresql://socialhub:development-only-socialhub@127.0.0.1:5457/socialhub".into(),
            redis_url: "redis://127.0.0.1:6387/0".into(),
            development: false,
            beta_public_media_without_csam: false,
            allow_development_fixtures: false,
            s3_endpoint: "http://127.0.0.1:9017".into(),
            s3_access_key: "GK00000000000000000000000000000001".into(),
            s3_secret_key: "0000000000000000000000000000000000000000000000000000000000000002"
                .into(),
            s3_bucket: "socialhub-encrypted".into(),
            s3_region: "garage".into(),
            s3_addressing: "path".into(),
            rp_id: "localhost".into(),
            origin: "http://localhost:8017".into(),
            cors_origins: vec!["http://localhost:5177".into()],
            smtp_host: None,
            smtp_port: 587,
            smtp_user: None,
            smtp_password: None,
            brevo_api_key: None,
            smtp_from: "accounts@localhost".into(),
            smtp_tls: "starttls".into(),
            signup_email_domain: None,
            signup_email_allowlist: false,
            signup_cap: None,
            authenticator_key: None,
            identifier_key: None,
            franking_keys: None,
            diagnostic_discord_webhook: None,
            catalog_removal_discord_webhook: None,
            numbers_discord_webhook: None,
            numbers: crate::numbers::NumbersSettings::default(),
            contact_discovery_seed: None,
            contact_discovery_snapshot: None,
            contact_discovery_permit_seed: None,
            product_name: "SocialHub".into(),
            web_url: None,
            email_links_url: None,
            anonymous_pow_bits: 18,
            test_account_secret: None,
            limits: crate::limits::Limits::default(),
            moderation: crate::moderation::ModerationSettings::default(),
            community_cloud_review: false,
            ai_detection: crate::ai_detect::AiDetectionSettings::default(),
            csam: crate::csam::CsamSettings::default(),
            telegram_bot_token: None,
            telegram_api_base: "https://api.telegram.org".into(),
            buffer_api_url: "https://api.buffer.com".into(),
            buffer_upload_url: "https://uploads.buffer.com".into(),
            crosspost_timeout: std::time::Duration::from_secs(120),
            crosspost_answer: std::time::Duration::from_secs(20),
            calls: crate::calls::CallSettings::default(),
            turn_secret: None,
            apns_key: None,
            apns_key_id: None,
            apns_url: None,
            apns_team_id: None,
            chat_relay_early_delete: false,
            free_one_device: false,
            billing: crate::billing::BillingSettings::default(),
            stripe_secret_key: None,
            stripe_publishable_key: None,
            stripe_webhook_secret: None,
            stripe_mode: crate::billing::stripe::Mode::Test,
            stripe_live_enabled: false,
            stripe_api_base: "https://api.stripe.com".into(),
            apple_iap_key_id: None,
            apple_iap_issuer_id: None,
            apple_iap_private_key: None,
            apple_iap_api_base: None,
        }
    }
}
impl Settings {
    pub fn from_env() -> anyhow::Result<Self> {
        dotenvy::dotenv().ok();
        let mut m = serde_json::Map::new();
        for (k, v) in std::env::vars() {
            if let Some(k) = k.strip_prefix("SOCIALHUB_") {
                let key = k.to_lowercase();
                let v = match key.as_str() {
                    "development"
                    | "allow_development_fixtures"
                    | "signup_email_allowlist"
                    | "beta_public_media_without_csam"
                    | "community_cloud_review"
                    | "chat_relay_early_delete"
                    | "free_one_device"
                    | "stripe_live_enabled" => Value::Bool(matches!(
                        v.to_lowercase().as_str(),
                        "true" | "1" | "yes" | "on"
                    )),
                    "smtp_port" | "anonymous_pow_bits" => serde_json::from_str(&v)?,
                    // Empty means unset (the staging compose file passes them through).
                    "signup_cap"
                    | "signup_email_domain"
                    | "contact_discovery_seed"
                    | "contact_discovery_snapshot"
                    | "contact_discovery_permit_seed"
                    | "stripe_mode"
                        if v.trim().is_empty() =>
                    {
                        continue
                    }
                    "signup_cap" => serde_json::from_str(&v)?,
                    "limits" | "moderation" | "ai_detection" | "csam" | "calls" | "billing"
                    | "numbers"
                        if v.trim().is_empty() =>
                    {
                        continue
                    }
                    "cors_origins" | "limits" | "moderation" | "ai_detection" | "csam"
                    | "calls" | "billing" | "numbers" => serde_json::from_str(&v)?,
                    _ => Value::String(v),
                };
                m.insert(key, v);
            }
        }
        let mut s: Self = serde_json::from_value(Value::Object(m))?;
        s.database_url = s
            .database_url
            .replacen("postgresql+psycopg://", "postgresql://", 1);
        s.moderation.typesafe_api_key = std::env::var("SOCIALHUB_TYPESAFE_API_KEY")
            .ok()
            .filter(|k| !k.is_empty());
        let env = |k: &str| std::env::var(k).ok().filter(|v| !v.is_empty());
        s.ai_detection.api_user = env("SOCIALHUB_SIGHTENGINE_API_USER");
        s.ai_detection.api_secret = env("SOCIALHUB_SIGHTENGINE_API_SECRET");
        s.csam.arachnid_user = env("SOCIALHUB_ARACHNID_USER");
        s.csam.arachnid_token = env("SOCIALHUB_ARACHNID_TOKEN");
        s.turn_secret = env("SOCIALHUB_TURN_SECRET");
        let secret = |k: &str| env(k).map(crate::billing::stripe::Secret::from);
        s.stripe_secret_key = secret("SOCIALHUB_STRIPE_SECRET_KEY");
        s.stripe_publishable_key = secret("SOCIALHUB_STRIPE_PUBLISHABLE_KEY");
        s.stripe_webhook_secret = secret("SOCIALHUB_STRIPE_WEBHOOK_SECRET");
        s.apple_iap_key_id = env("SOCIALHUB_APPLE_IAP_KEY_ID");
        s.apple_iap_issuer_id = env("SOCIALHUB_APPLE_IAP_ISSUER_ID");
        s.apple_iap_private_key = env("SOCIALHUB_APPLE_IAP_PRIVATE_KEY");
        s.apple_iap_api_base = env("SOCIALHUB_APPLE_IAP_API_BASE");
        // Production's compose file fixes `Production`; staging keeps the default `Sandbox`.
        if let Some(e) = env("SOCIALHUB_APPLE_ENVIRONMENT") {
            anyhow::ensure!(
                matches!(e.as_str(), "Sandbox" | "Production"),
                "SOCIALHUB_APPLE_ENVIRONMENT must be Sandbox or Production"
            );
            s.billing.apple.environment = e;
        }
        if let Some(base) = env("SOCIALHUB_STRIPE_API_BASE") {
            s.stripe_api_base = base;
        }
        s.test_account_secret = env("SOCIALHUB_TEST_ACCOUNT_SECRET");
        s.apns_key_id = env("SOCIALHUB_APNS_KEY_ID");
        s.apns_team_id = env("SOCIALHUB_APNS_TEAM_ID");
        s.apns_url = env("SOCIALHUB_APNS_URL");
        s.apns_key = match env("SOCIALHUB_APNS_KEY_FILE") {
            Some(path) => Some(std::fs::read_to_string(path)?),
            None => env("SOCIALHUB_APNS_KEY"),
        };
        s.csam.google_key = env("SOCIALHUB_GOOGLE_CSAI_KEY");
        if s.moderation.admin_email.is_none() {
            s.moderation.admin_email = std::env::var("SOCIALHUB_ADMIN_EMAIL")
                .ok()
                .filter(|e| e.contains('@'));
        }
        s.moderation.openrouter_api_key = std::env::var("SOCIALHUB_OPENROUTER_API_KEY")
            .ok()
            .filter(|k| !k.is_empty());
        s.validate()?;
        Ok(s)
    }
    /// Why billing must stay off with these settings, if it must (a reason code, never a key).
    /// `None`: no keys at all, or keys that match the explicit mode. Live mode also needs a
    /// production server (no development mode, Stripe's real API) and the owner's switch.
    pub fn billing_refusal(&self) -> Option<&'static str> {
        use crate::billing::stripe::{key_mode, Mode};
        let keys = [&self.stripe_secret_key, &self.stripe_publishable_key];
        if keys.iter().all(|k| k.is_none()) && self.stripe_webhook_secret.is_none() {
            return None;
        }
        if let Some(key) = &self.stripe_secret_key {
            if !(key.starts_with("sk_") || key.starts_with("rk_")) {
                return Some("invalid_secret_key");
            }
        }
        if let Some(key) = &self.stripe_publishable_key {
            if !key.starts_with("pk_") {
                return Some("invalid_publishable_key");
            }
        }
        if self
            .stripe_webhook_secret
            .as_ref()
            .is_some_and(|k| !k.starts_with("whsec_"))
        {
            return Some("invalid_webhook_secret");
        }
        for key in keys.into_iter().flatten() {
            if key_mode(key) != Some(self.stripe_mode) {
                return Some(match self.stripe_mode {
                    Mode::Live => "test_key_in_live_mode",
                    Mode::Test => "live_key_outside_live_mode",
                });
            }
        }
        if self.stripe_mode == Mode::Live {
            if self.development || self.allow_development_fixtures {
                return Some("live_mode_in_development");
            }
            if self.stripe_api_base.trim_end_matches('/') != "https://api.stripe.com" {
                return Some("live_mode_needs_stripe_api");
            }
            if !self.stripe_live_enabled {
                return Some("live_switch_off");
            }
        }
        None
    }
    pub fn web_url(&self) -> &str {
        self.web_url.as_deref().unwrap_or(&self.origin)
    }
    pub(crate) fn beta_media_exception(&self) -> bool {
        self.beta_public_media_without_csam && self.csam.hash_providers.is_empty()
    }

    pub fn validate(&self) -> anyhow::Result<()> {
        self.moderation.validate(self.development)?;
        self.ai_detection.validate(self.development)?;
        self.csam.validate(self.development)?;
        // A wrong or mismatched Stripe key does not stop the server: billing turns itself off
        // (`billing_refusal`) and the app works as without keys. Only the mode name is checked
        // here, by serde (`test` or `live`).
        anyhow::ensure!(
            self.development || self.identifier_key.as_ref().is_some_and(|k| k.len() >= 32),
            "SOCIALHUB_IDENTIFIER_KEY (at least 32 characters, from Vault) is required outside development"
        );
        anyhow::ensure!(
            !self.allow_development_fixtures || self.development,
            "development fixtures require development mode"
        );
        anyhow::ensure!(
            self.database_url.starts_with("postgresql"),
            "PostgreSQL is required for transactional acceptance tests"
        );
        anyhow::ensure!(
            self.development || !self.database_url.contains("development-only"),
            "Configure production credentials or explicitly enable local development"
        );
        anyhow::ensure!(
            matches!(self.smtp_tls.as_str(), "starttls" | "tls"),
            "SOCIALHUB_SMTP_TLS must be starttls or tls"
        );
        if let Some(key) = &self.brevo_api_key {
            anyhow::ensure!(
                !key.is_empty() && reqwest::header::HeaderValue::from_str(key).is_ok(),
                "Invalid Brevo API credential"
            );
            anyhow::ensure!(
                self.smtp_from.parse::<lettre::Address>().is_ok(),
                "Configure a verified sender email address for Brevo"
            );
        }
        if let Some(domain) = &self.signup_email_domain {
            anyhow::ensure!(
                domain.contains('.')
                    && domain.len() <= 253
                    && domain.split('.').all(|label| {
                        !label.is_empty()
                            && label.len() <= 63
                            && !label.starts_with('-')
                            && !label.ends_with('-')
                            && label
                                .bytes()
                                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
                    }),
                "SOCIALHUB_SIGNUP_EMAIL_DOMAIN must be a lowercase DNS domain"
            );
        }
        anyhow::ensure!(
            !self.product_name.trim().is_empty()
                && self.product_name.len() <= 60
                && !self.product_name.contains(['\n', '\r']),
            "SOCIALHUB_PRODUCT_NAME must be a short single line"
        );
        anyhow::ensure!(
            self.anonymous_pow_bits <= 24 && (self.development || self.anonymous_pow_bits >= 12),
            "SOCIALHUB_ANONYMOUS_POW_BITS must be 12–24 (0–24 in development)"
        );
        anyhow::ensure!(
            self.limits.guest_pow.max_bits <= 24,
            "limits.guest_pow.max_bits must be at most 24"
        );
        anyhow::ensure!(
            self.test_account_secret
                .as_ref()
                .is_none_or(|k| k.len() >= 32 && k.bytes().all(|b| b.is_ascii_graphic())),
            "SOCIALHUB_TEST_ACCOUNT_SECRET must be at least 32 visible ASCII characters"
        );
        if self.beta_media_exception() {
            anyhow::ensure!(
                self.moderation
                    .admin_email
                    .as_ref()
                    .is_some_and(|e| e.contains('@')),
                "the beta public media exception requires SOCIALHUB_ADMIN_EMAIL"
            );
            eprintln!(
                "WARNING: beta public post media exception is enabled; hash rechecks are queued"
            );
        } else if !self.development && self.csam.hash_providers.is_empty() {
            // Not fatal (the server keeps public pictures waiting instead), but loud.
            eprintln!("WARNING: no CSAM hash provider is configured (SOCIALHUB_CSAM): public pictures wait and profile pictures are refused until one is");
        }
        Ok(())
    }
}
#[derive(Clone)]
pub struct AppState {
    /// Development and tests only: seconds added to "now" for strikes and restrictions.
    pub clock_offset: std::sync::Arc<std::sync::atomic::AtomicI64>,
    pub pool: PgPool,
    pub settings: Settings,
    pub objects: ObjectStore,
    pub cache: redis::Client,
    pub(crate) discovery_snapshot: Option<std::sync::Arc<crate::contact_buckets::Snapshot>>,
    pub(crate) discovery_permits:
        Option<std::sync::Arc<socialhub_crypto::contact_discovery::PermitKeySchedule>>,
    pub(crate) discovery_key:
        Option<std::sync::Arc<socialhub_crypto::contact_discovery::DiscoveryKey>>,
    /// In-process counters: the fallback rate limiter used while Dragonfly fails, and the guest
    /// proof-of-work spike level (limits.rs).
    pub local: std::sync::Arc<crate::limits::Local>,
    /// Per-slot QR tag tables (qr_keys.rs), a cache only.
    pub(crate) qr_tags: std::sync::Arc<crate::qr_keys::TagCache>,
}
impl AppState {
    pub async fn connect(mut settings: Settings) -> anyhow::Result<Self> {
        settings.validate()?;
        crate::security::set_identifier_key(settings.identifier_key.as_deref());
        crate::franking::set_keys(crate::franking::parse_keys(
            settings.franking_keys.as_deref().unwrap_or(""),
        )?);
        let pool = PgPoolOptions::new()
            .max_connections(20)
            .connect(&settings.database_url)
            .await?;
        let objects = ObjectStore::new(&settings)?;
        let cache = redis::Client::open(settings.redis_url.as_str())?;
        let discovery_key = settings
            .contact_discovery_seed
            .take()
            .map(|seed| {
                let mut bytes = [0; 32];
                hex::decode_to_slice(seed, &mut bytes)
                    .map_err(|_| anyhow::anyhow!("invalid contact discovery seed"))?;
                socialhub_crypto::contact_discovery::DiscoveryKey::from_seed(&bytes)
                    .map(std::sync::Arc::new)
            })
            .transpose()?;
        let discovery_snapshot = settings
            .contact_discovery_snapshot
            .as_deref()
            .map(|path| {
                anyhow::ensure!(
                    settings.development,
                    "contact discovery snapshots are development only"
                );
                crate::contact_buckets::Snapshot::open(path).map(std::sync::Arc::new)
            })
            .transpose()?;
        let discovery_permits = settings
            .contact_discovery_permit_seed
            .take()
            .map(|seed| {
                anyhow::ensure!(
                    settings.development,
                    "contact discovery permit issuer is development only"
                );
                let mut bytes = [0; 32];
                hex::decode_to_slice(seed, &mut bytes)
                    .map_err(|_| anyhow::anyhow!("invalid contact discovery permit seed"))?;
                Ok::<_, anyhow::Error>(std::sync::Arc::new(
                    socialhub_crypto::contact_discovery::PermitKeySchedule::new(bytes),
                ))
            })
            .transpose()?;
        Ok(Self {
            clock_offset: Default::default(),
            pool,
            settings,
            objects,
            cache,
            discovery_key,
            discovery_snapshot,
            discovery_permits,
            local: Default::default(),
            qr_tags: Default::default(),
        })
    }
    /// "Now" for strikes and restrictions (shifted only by the development clock).
    pub fn now(&self) -> chrono::DateTime<chrono::Utc> {
        chrono::Utc::now()
            + chrono::Duration::seconds(
                self.clock_offset.load(std::sync::atomic::Ordering::Relaxed),
            )
    }
    pub async fn migrate(&self) -> anyhow::Result<()> {
        sqlx::migrate!("./migrations").run(&self.pool).await?;
        self.convert_to_keyed().await?;
        Ok(())
    }
    /// Migration 0017's data step, which needs the identifier key: plaintext signup emails and
    /// follower ids become keyed hashes, then the old tables are dropped. Idempotent.
    async fn convert_to_keyed(&self) -> anyhow::Result<()> {
        let mut tx = self.pool.begin().await?;
        let old: bool = sqlx::query_scalar("SELECT to_regclass('signup_allowlist') IS NOT NULL")
            .fetch_one(&mut *tx)
            .await?;
        if old {
            let emails: Vec<String> = sqlx::query_scalar("SELECT email FROM signup_allowlist")
                .fetch_all(&mut *tx)
                .await?;
            for email in emails {
                sqlx::query(
                    "INSERT INTO signup_allowed(email_key) VALUES($1) ON CONFLICT DO NOTHING",
                )
                .bind(crate::security::email_key(&email))
                .execute(&mut *tx)
                .await?;
            }
            sqlx::query("DROP TABLE signup_allowlist")
                .execute(&mut *tx)
                .await?;
        }
        let old: bool = sqlx::query_scalar("SELECT to_regclass('follows') IS NOT NULL")
            .fetch_one(&mut *tx)
            .await?;
        if old {
            let rows: Vec<(String, String)> =
                sqlx::query_as("SELECT owner_id, peer_id FROM follows")
                    .fetch_all(&mut *tx)
                    .await?;
            for (owner, peer) in rows {
                sqlx::query("INSERT INTO follow_edges(owner_key,peer_id) VALUES($1,$2) ON CONFLICT DO NOTHING")
                    .bind(crate::security::follower_key(&owner))
                    .bind(peer)
                    .execute(&mut *tx)
                    .await?;
            }
            sqlx::query("DROP TABLE follows").execute(&mut *tx).await?;
        }
        tx.commit().await?;
        Ok(())
    }
}
#[derive(Clone, Debug, FromRow, Serialize)]
pub struct Account {
    pub id: String,
    pub email: Option<String>,
    pub username: Option<String>,
    pub bundle: Option<Value>,
    pub device_origin: bool,
    pub auth_public_key: String,
    pub signing_public_key: String,
    pub receiving_public_key: String,
    pub revision: i32,
    pub share_met_history: bool,
    pub met_min_version: i32,
    pub close_min_version: i32,
    pub plan: String,
    pub profile_status: String,
    pub public_profile: Value,
    pub created_at: chrono::DateTime<chrono::Utc>,
    /// Listed in the public People directory (docs/specs/message-requests.md).
    pub discovery_listed: bool,
    /// Accepts message requests from people they haven't met.
    pub message_requests_open: bool,
    #[sqlx(default)]
    #[serde(skip_serializing)]
    pub contact_discovery: bool,
    /// Made by this project's own test/check automation (migration 0039): never shown to real
    /// people in public discovery.
    pub synthetic: bool,
    /// Post-quantum identity (`bundle.pq`, migration 0041): set once, then immutable.
    pub pq_identity: Option<Value>,
    /// The language emails and pushes use (migration 0065; `None`: English). docs/i18n.md.
    #[sqlx(default)]
    #[serde(skip_serializing)]
    pub language: Option<String>,
}
impl Account {
    pub fn anonymous(&self) -> bool {
        self.email.is_none()
    }
}
pub fn public(a: &Account) -> Value {
    let mut identity = serde_json::json!({"id":a.id,"username":a.username.as_deref().unwrap_or(""),"auth_public_key":a.auth_public_key,"signing_public_key":a.signing_public_key,"receiving_public_key":a.receiving_public_key});
    if let Some(pq) = &a.pq_identity {
        identity["pq"] = pq.clone();
    }
    identity["anonymous"] = serde_json::json!(a.anonymous());
    if let Some(interests) = crate::interests::public_interests(&a.public_profile) {
        identity["interests"] = interests;
    }
    if let Some(fields) = a.public_profile["filter_profile"].as_object() {
        identity["filter_profile"] = Value::Object(fields.clone());
    }
    identity
}
pub fn paid(s: &Settings, a: &Account) -> Result<()> {
    let fixture =
        s.development && s.allow_development_fixtures && a.profile_status == "development_fixture";
    if a.anonymous() || a.plan == "free" || (a.profile_status != "validated" && !fixture) {
        return Err(ApiError::new(403, "validated_paid_profile_required"));
    }
    Ok(())
}
