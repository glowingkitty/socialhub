//! Watches production from ANOTHER server (never from the one it watches) and tells the owner on
//! Discord when the website, the API, email sending, the payment webhook or a backup fails, and when
//! it works again. One run checks once; a systemd timer repeats it (`infra/dev-host/systemd`).
//! Alerts name the part and the technical reason only, never personal data.
//!
//! Settings (environment): `WATCH_SITE`, `WATCH_API` (…/api), `WATCH_SSH` (user@host), optional
//! `WATCH_STATE` (state file), `WATCH_LABEL` (put before every message, for a drill).
use serde_json::{json, Map, Value};
use std::{
    collections::BTreeMap,
    env, fs,
    io::Write,
    path::{Path, PathBuf},
    process::{Command, ExitCode, Stdio},
    time::{SystemTime, UNIX_EPOCH},
};

const PROBE: &str = include_str!("probe.sh");
const REPEAT: i64 = 6 * 3600;
const LOW_CREDITS: i64 = 30;
const BACKUP_HOURS: i64 = 27;

/// One part of production: what is wrong with it (`None`: fine), and how many bad checks in a
/// row it takes before the owner hears about it.
struct Check {
    key: &'static str,
    name: &'static str,
    after: i64,
    problem: Option<String>,
}

fn check(key: &'static str, name: &'static str, after: i64, problem: Option<String>) -> Check {
    Check {
        key,
        name,
        after,
        problem,
    }
}

/// The parts seen from outside. `get` returns (HTTP status, body); status 0 is no answer.
fn outside(site: (u16, String), api: (u16, String)) -> Vec<Check> {
    let code = |status: u16| {
        if status == 0 {
            "no answer".to_owned()
        } else {
            format!("answer {status}")
        }
    };
    vec![
        check(
            "site",
            "Website",
            2,
            match &site {
                (200, body) if body.contains("assets/index-") => None,
                (200, _) => Some("the page is empty or not ours".into()),
                (status, _) => Some(code(*status)),
            },
        ),
        check(
            "api",
            "Server (API)",
            2,
            match &api {
                (200, body) if !body.trim().is_empty() => None,
                (200, _) => Some("empty answer".into()),
                (status, _) => Some(code(*status)),
            },
        ),
    ]
}

fn parse(text: &str) -> BTreeMap<String, String> {
    text.lines()
        .filter_map(|line| line.split_once('='))
        .map(|(k, v)| (k.trim().to_owned(), v.trim().to_owned()))
        .collect()
}

/// The parts only the server itself can tell. An unfinished probe says nothing about them.
fn inside(probe: Option<&BTreeMap<String, String>>, webhook_status: u16) -> Vec<Check> {
    let Some(p) = probe.filter(|p| p.get("probe").is_some_and(|v| v == "done")) else {
        return vec![check(
            "probe",
            "Checks on the server",
            3,
            Some("the server could not be asked about email, payments and backups".into()),
        )];
    };
    let text = |key: &str| p.get(key).map(String::as_str).unwrap_or("");
    let number = |key: &str| text(key).parse::<i64>().ok();
    let mail = match (
        text("mail_code"),
        number("mail_errors").unwrap_or(0),
        number("mail_credits"),
    ) {
        ("200", _, Some(left)) if left <= 0 => {
            Some("no emails left in the email account today".into())
        }
        ("200", errors, _) if errors > 0 => {
            Some(format!("{errors} emails failed in the last 10 minutes"))
        }
        ("200", _, Some(left)) if left < LOW_CREDITS => Some(format!(
            "only {left} emails left in the email account today"
        )),
        ("200", ..) => None,
        ("401" | "403", ..) => Some("the email service refuses our key or server address".into()),
        (code, ..) => Some(format!(
            "the email service answers {}",
            if code.is_empty() || code == "000" {
                "nothing"
            } else {
                code
            }
        )),
    };
    let webhook = if text("billing_on") == "1" {
        // Our unsigned test call must be refused as unsigned (400); 503 means payments refuse to run.
        match (webhook_status, text("webhook_undelivered")) {
            (400, "0") => None,
            (400, "error" | "") => {
                Some("Stripe could not be asked about undelivered messages".into())
            }
            (400, count) => Some(format!(
                "{count} payment messages from Stripe were not delivered"
            )),
            (status, _) => Some(format!(
                "the payment webhook answers {status} instead of 400"
            )),
        }
    } else {
        None
    };
    let age = number("backup_age_h").unwrap_or(999);
    let backup = if text("unit_socialhub-backup") != "success" {
        Some("the last backup run failed".into())
    } else if age > BACKUP_HOURS {
        Some(format!(
            "no successful backup for more than {BACKUP_HOURS} hours"
        ))
    } else if text("unit_socialhub-restore-test") != "success" {
        Some("the daily check of the newest backup failed".into())
    } else {
        None
    };
    vec![
        check("probe", "Checks on the server", 3, None),
        check("mail", "Sending emails", 2, mail),
        check("webhook", "Payment messages (Stripe webhook)", 2, webhook),
        check("backup", "Backup", 1, backup),
    ]
}

fn lasted(seconds: i64) -> String {
    match seconds / 60 {
        0..=1 => "about a minute".into(),
        m @ 2..=119 => format!("{m} minutes"),
        m => format!("{} hours", m / 60),
    }
}

/// Remembers one check's result and says what the owner should read now, if anything.
fn note(state: &mut Map<String, Value>, c: &Check, now: i64) -> Option<String> {
    let old = state.get(c.key).cloned().unwrap_or(json!({}));
    let number = |key: &str| old[key].as_i64().unwrap_or(0);
    let Some(problem) = &c.problem else {
        state.remove(c.key);
        return (number("told") != 0).then(|| {
            format!(
                "✅ {} works again (it failed for {}).",
                c.name,
                lasted(now - number("since"))
            )
        });
    };
    let bad = number("bad") + 1;
    let since = if number("since") == 0 {
        now
    } else {
        number("since")
    };
    let told = number("told");
    let tell = bad >= c.after && (told == 0 || now - told >= REPEAT);
    state.insert(
        c.key.into(),
        json!({"bad": bad, "since": since, "told": if tell { now } else { told }}),
    );
    tell.then(|| {
        if told == 0 {
            format!("🚨 {} is failing: {problem}.", c.name)
        } else {
            format!(
                "🚨 {} is still failing, for {} now: {problem}.",
                c.name,
                lasted(now - since)
            )
        }
    })
}

fn run(program: &str, args: &[&str], input: &str) -> Option<String> {
    let mut child = Command::new(program)
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let mut stdin = child.stdin.take()?;
    // A program that ends before reading everything is judged by its exit status.
    let _ = stdin.write_all(input.as_bytes());
    drop(stdin);
    let out = child.wait_with_output().ok()?;
    out.status
        .success()
        .then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

fn http(url: &str, extra: &[&str]) -> (u16, String) {
    let mut args = vec![
        "-4",
        "-sS",
        "--max-time",
        "15",
        "--retry",
        "1",
        "-w",
        "\n%{http_code}",
    ];
    args.extend(extra);
    args.push(url);
    let text = run("curl", &args, "").unwrap_or_default();
    let (body, code) = text.rsplit_once('\n').unwrap_or(("", "0"));
    (code.parse().unwrap_or(0), body.to_owned())
}

/// Through the dev host's one message gate (kind "alarm": also at night), then its sender.
fn send(message: &str, folder: &Path) -> bool {
    let ask = json!({"kind": "alarm", "project": "socialhub", "text": message, "sender": "socialhub-watch"});
    let Some(answer) = run("devhost", &["notify", "decide"], &ask.to_string()) else {
        return false;
    };
    let answer: Value = serde_json::from_str(&answer).unwrap_or_default();
    let (Some("send"), Some(text)) = (answer["action"].as_str(), answer["message"].as_str()) else {
        return false;
    };
    let file = folder.join("message.txt");
    fs::write(&file, text).is_ok()
        && run(
            "notify-marco",
            &["raw", "--file", &file.to_string_lossy()],
            "",
        )
        .is_some()
}

fn main() -> ExitCode {
    let (Ok(site), Ok(api), Ok(ssh)) = (
        env::var("WATCH_SITE"),
        env::var("WATCH_API"),
        env::var("WATCH_SSH"),
    ) else {
        eprintln!("set WATCH_SITE, WATCH_API and WATCH_SSH");
        return ExitCode::from(2);
    };
    let file = env::var("WATCH_STATE")
        .map(PathBuf::from)
        .unwrap_or_else(|_| {
            PathBuf::from(env::var("HOME").unwrap_or_default())
                .join(".local/state/socialhub-watch/state.json")
        });
    let folder = file.parent().unwrap_or(Path::new(".")).to_path_buf();
    if fs::create_dir_all(&folder).is_err() {
        eprintln!("cannot write {}", folder.display());
        return ExitCode::FAILURE;
    }
    // This server offline itself: nothing can be said about production, and nothing sent.
    if http("https://discord.com/api/v10/gateway", &[]).0 != 200 {
        eprintln!("no connection to Discord from here; not judging production");
        return ExitCode::FAILURE;
    }
    let mut checks = outside(http(&site, &[]), http(&format!("{api}/health"), &[]));
    let probe = run(
        "ssh",
        &[
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=10",
            "-o",
            "ServerAliveInterval=10",
            "-o",
            "ServerAliveCountMax=3",
            &ssh,
            "timeout 90 bash -s",
        ],
        PROBE,
    )
    .map(|text| parse(&text));
    let hook = http(
        &format!("{api}/billing/webhook"),
        &[
            "-X",
            "POST",
            "-H",
            "content-type: application/json",
            "-d",
            "{}",
        ],
    )
    .0;
    checks.extend(inside(probe.as_ref(), hook));

    let mut state: Value = fs::read_to_string(&file)
        .ok()
        .and_then(|t| serde_json::from_str(&t).ok())
        .unwrap_or(json!({}));
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let mut parts = state["checks"].as_object().cloned().unwrap_or_default();
    let mut waiting: Vec<String> = state["waiting"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|v| v.as_str().map(str::to_owned))
        .collect();
    let label = env::var("WATCH_LABEL").unwrap_or_default();
    let news: Vec<String> = checks
        .iter()
        .filter_map(|c| note(&mut parts, c, now))
        .collect();
    if !news.is_empty() {
        waiting.push(format!("**SocialHub** {label}\n{}", news.join("\n")));
    }
    for c in &checks {
        println!("{}: {}", c.key, c.problem.as_deref().unwrap_or("ok"));
    }
    // What could not be sent stays for the next run.
    waiting.retain(|message| {
        let sent = send(message, &folder);
        println!(
            "message {}",
            if sent {
                "sent"
            } else {
                "NOT sent, kept for the next run"
            }
        );
        !sent
    });
    let undelivered = !waiting.is_empty();
    state = json!({"checks": parts, "waiting": waiting, "ran_at": now});
    let next = file.with_extension("new");
    if fs::write(&next, state.to_string())
        .and_then(|()| fs::rename(&next, &file))
        .is_err()
        || undelivered
    {
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::*;

    const GOOD: &str = "mail_code=200\nmail_credits=280\nmail_errors=0\nbilling_on=1\nwebhook_undelivered=0\nbackup_age_h=3\nunit_socialhub-backup=success\nunit_socialhub-restore-test=success\nprobe=done\n";

    fn failing(text: &str, hook: u16) -> Vec<&'static str> {
        inside(Some(&parse(text)), hook)
            .into_iter()
            .filter(|c| c.problem.is_some())
            .map(|c| c.key)
            .collect()
    }

    #[test]
    fn a_healthy_server_raises_nothing() {
        assert!(failing(GOOD, 400).is_empty());
        let site = (200, "<script src=/assets/index-abc.js>".to_owned());
        assert!(outside(site, (200, "{\"ok\":true}".into()))
            .iter()
            .all(|c| c.problem.is_none()));
    }

    #[test]
    fn each_failure_is_seen() {
        assert_eq!(
            failing(&GOOD.replace("mail_code=200", "mail_code=401"), 400),
            ["mail"]
        );
        assert_eq!(
            failing(&GOOD.replace("mail_errors=0", "mail_errors=2"), 400),
            ["mail"]
        );
        assert_eq!(
            failing(&GOOD.replace("mail_credits=280", "mail_credits=0"), 400),
            ["mail"]
        );
        assert!(failing(&GOOD.replace("mail_credits=280", "mail_credits="), 400).is_empty());
        assert_eq!(
            failing(&GOOD.replace("undelivered=0", "undelivered=3"), 400),
            ["webhook"]
        );
        assert_eq!(failing(GOOD, 503), ["webhook"]);
        assert_eq!(
            failing(&GOOD.replace("backup_age_h=3", "backup_age_h=28"), 400),
            ["backup"]
        );
        assert_eq!(
            failing(
                &GOOD.replace("socialhub-backup=success", "socialhub-backup=exit-code"),
                400
            ),
            ["backup"]
        );
        // An empty 200 is not health (24 Dec 2026).
        let seen = outside((200, String::new()), (200, String::new()));
        assert!(seen.iter().all(|c| c.problem.is_some()));
        assert!(outside((0, String::new()), (502, "x".into()))
            .iter()
            .all(|c| c.problem.is_some()));
    }

    #[test]
    fn payments_switched_off_are_no_failure() {
        assert!(failing(&GOOD.replace("billing_on=1", "billing_on=0"), 503).is_empty());
    }

    #[test]
    fn a_cut_off_probe_judges_only_itself() {
        assert_eq!(failing("mail_code=401\n", 400), ["probe"]);
        assert_eq!(inside(None, 0).len(), 1);
    }

    #[test]
    fn one_message_when_it_fails_one_when_it_works() {
        let mut state = Map::new();
        let bad = check("api", "Server (API)", 2, Some("no answer".into()));
        let good = check("api", "Server (API)", 2, None);
        assert_eq!(note(&mut state, &bad, 1000), None);
        assert_eq!(
            note(&mut state, &bad, 1120).as_deref(),
            Some("🚨 Server (API) is failing: no answer.")
        );
        assert_eq!(note(&mut state, &bad, 1240), None);
        assert!(note(&mut state, &bad, 1120 + REPEAT)
            .unwrap()
            .contains("still failing, for 6 hours"));
        assert_eq!(
            note(&mut state, &good, 1600 + REPEAT).as_deref(),
            Some("✅ Server (API) works again (it failed for 6 hours).")
        );
        assert_eq!(note(&mut state, &good, 1700 + REPEAT), None);
        // One short hiccup stays silent.
        assert_eq!(note(&mut state, &bad, 9_000_000), None);
        assert_eq!(note(&mut state, &good, 9_000_120), None);
    }
}
