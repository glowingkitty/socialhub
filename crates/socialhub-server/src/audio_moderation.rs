//! The independent check of a public post's audio clip (docs/specs/posting.md "Audio clips";
//! owner decision 13 Dec 2026).
//!
//! The author transcribes on the device and may edit that transcript; it is shown with the post
//! and checked as post text. A modified client could send a transcript that is not what the clip
//! says, so a public clip (already readable by anyone) is also transcribed here, by the same
//! small model as the web app (Whistle, ~17 MB, no outside provider), and that text goes through
//! the normal text check. Only the verdict is kept: the text is dropped at once.
//!
//! The work is bounded so it can never take the server over: one job at a time per worker, run
//! in a child process at the lowest CPU priority with one thread, a memory limit and a timeout,
//! for clips of at most three minutes (the public media validator). Jobs wait in
//! `audio_moderation`, and the post stays pending until its clip has a verdict.

use crate::{
    error::{ApiError, Result},
    moderation::{Outcome, Verdict},
    moderation_flow::{audio_item, MAX_PUBLIC_AUDIO_BYTES},
    state::AppState,
};
use serde_json::{json, Value};
use std::time::{Duration, Instant};

/// Transcription attempts before a person reviews the post instead.
const MAX_ATTEMPTS: i32 = 3;
/// A job left `working` this long (a worker restarted mid-job) is taken again.
const STALE_MINUTES: i64 = 15;
const SAMPLE_RATE: usize = 16_000;
/// The default model location in the server image (infra/staging/Dockerfile).
const DEFAULT_MODEL: &str = "/usr/local/share/socialhub/whistle.cact";
/// Tests and development: the mock transcriber reads text the test embedded in the samples.
const MOCK_MARKER: &[u8] = b"MOCKTEXT:";

/// What a public post's clip needs before the post can be decided.
#[derive(Debug)]
pub enum AudioCheck {
    /// No clip, or the post is not public.
    None,
    /// Queued or being transcribed: the post waits.
    Pending,
    /// The verdict on the server's own transcript, with the clip's media index.
    Done(usize, Verdict),
}

/// The verdict for a public post's clip; queues the clip (and remembers the post) when there is none.
pub async fn verdict_for(state: &AppState, post_id: &str, media: &Value) -> Result<AudioCheck> {
    let Some((index, clip)) = media
        .as_array()
        .into_iter()
        .flatten()
        .enumerate()
        .find(|(_, m)| audio_item(m))
    else {
        return Ok(AudioCheck::None);
    };
    let object = clip["object_id"].as_str().unwrap_or_default();
    let row: Option<(String, Option<Value>)> = sqlx::query_as(
        "INSERT INTO audio_moderation(object_id,manifest,post_ids) VALUES($1,$2,ARRAY[$3])
         ON CONFLICT (object_id) DO UPDATE SET post_ids=CASE WHEN $3=ANY(audio_moderation.post_ids)
           THEN audio_moderation.post_ids ELSE array_append(audio_moderation.post_ids,$3) END
         RETURNING status, verdict",
    )
    .bind(object)
    .bind(clip)
    .bind(post_id)
    .fetch_optional(&state.pool)
    .await?;
    Ok(match row {
        Some((status, Some(verdict))) if status == "done" => AudioCheck::Done(
            index,
            serde_json::from_value(verdict).map_err(|_| ApiError::unavailable())?,
        ),
        _ => AudioCheck::Pending,
    })
}

/// How the clip is transcribed on this server.
#[derive(Debug, Clone, PartialEq)]
enum Transcriber {
    Whistle(String),
    Mock,
    /// No model: a person reviews posts with public audio.
    Off,
}

fn transcriber(state: &AppState) -> Transcriber {
    let model = std::env::var("SOCIALHUB_WHISTLE_MODEL").unwrap_or_else(|_| DEFAULT_MODEL.into());
    match std::env::var("SOCIALHUB_AUDIO_TRANSCRIBER").as_deref() {
        Ok("whistle") => Transcriber::Whistle(model),
        Ok("mock") => Transcriber::Mock,
        Ok("off") => Transcriber::Off,
        _ if std::path::Path::new(&model).is_file() => Transcriber::Whistle(model),
        _ if state.settings.moderation.provider == "mock" => Transcriber::Mock,
        _ => Transcriber::Off,
    }
}

/// Resource use of one transcription (kept for capacity planning; no content).
#[derive(Debug, Default, Clone, Copy)]
pub struct Usage {
    pub audio_ms: u64,
    pub wall_ms: u64,
    pub cpu_ms: u64,
    pub max_rss_kb: u64,
}

/// The samples of a canonical 16 kHz mono 16-bit PCM WAV (what the core accepts for clips).
pub fn samples(wav: &[u8]) -> Option<Vec<f32>> {
    let header_ok = wav.len() > 44
        && &wav[0..4] == b"RIFF"
        && &wav[8..12] == b"WAVE"
        && &wav[12..16] == b"fmt "
        && u16::from_le_bytes([wav[20], wav[21]]) == 1
        && u16::from_le_bytes([wav[22], wav[23]]) == 1
        && u32::from_le_bytes([wav[24], wav[25], wav[26], wav[27]]) as usize == SAMPLE_RATE
        && u16::from_le_bytes([wav[34], wav[35]]) == 16
        && &wav[36..40] == b"data";
    if !header_ok || wav.len() as u64 > MAX_PUBLIC_AUDIO_BYTES {
        return None;
    }
    Some(
        wav[44..]
            .as_chunks::<2>()
            .0
            .iter()
            .map(|c| i16::from_le_bytes(*c) as f32 / 32_768.0)
            .collect(),
    )
}

/// The mock's transcript: text after `MOCKTEXT:` at the start of the samples, up to a NUL.
fn mock_transcript(wav: &[u8]) -> String {
    let data = wav.get(44..).unwrap_or_default();
    data.strip_prefix(MOCK_MARKER)
        .map(|rest| {
            let end = rest.iter().position(|b| *b == 0).unwrap_or(rest.len());
            String::from_utf8_lossy(&rest[..end]).into_owned()
        })
        .unwrap_or_default()
}

/// The child process (`socialhub-server transcribe-audio`): WAV on standard input, JSON
/// `{text, cpu_ms, max_rss_kb}` on standard output. Runs with one kernel thread.
pub fn transcribe_child(model_path: &str) -> anyhow::Result<()> {
    use sha2::Digest;
    use std::io::{Read, Write};
    let mut wav = vec![];
    std::io::stdin()
        .take(MAX_PUBLIC_AUDIO_BYTES + 1)
        .read_to_end(&mut wav)?;
    let samples = samples(&wav).ok_or_else(|| anyhow::anyhow!("invalid_audio"))?;
    let model = std::fs::read(model_path)?;
    let digest = hex::encode(sha2::Sha256::digest(&model));
    anyhow::ensure!(
        model.len() as u64 == socialhub_whistle::MODEL_BYTES
            && digest == socialhub_whistle::MODEL_SHA256,
        "whistle_model_mismatch"
    );
    socialhub_whistle::native::set_threads(1);
    let engine = socialhub_whistle::native::Transcriber::new(&model).map_err(anyhow::Error::msg)?;
    let text = engine.transcribe(&samples).map_err(anyhow::Error::msg)?;
    let (cpu_ms, max_rss_kb) = own_usage();
    let out = json!({"text": text, "cpu_ms": cpu_ms, "max_rss_kb": max_rss_kb});
    std::io::stdout().write_all(out.to_string().as_bytes())?;
    Ok(())
}

/// CPU time (user + system) and peak resident memory of this process.
fn own_usage() -> (u64, u64) {
    // SAFETY: getrusage only writes the struct it is given.
    let mut usage: libc::rusage = unsafe { std::mem::zeroed() };
    if unsafe { libc::getrusage(libc::RUSAGE_SELF, &mut usage) } != 0 {
        return (0, 0);
    }
    let ms = |t: libc::timeval| t.tv_sec as u64 * 1000 + t.tv_usec as u64 / 1000;
    (
        ms(usage.ru_utime) + ms(usage.ru_stime),
        usage.ru_maxrss as u64,
    )
}

/// Address space the child may map (`SOCIALHUB_AUDIO_MEMORY_MB`, default 2048). It reserves about
/// 1.2 GB on arm64 while its resident memory stays near 120 MB (measured on staging, 13 Dec 2026).
fn memory_limit() -> u64 {
    std::env::var("SOCIALHUB_AUDIO_MEMORY_MB")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(2048u64)
        * 1024
        * 1024
}

/// Transcribe in the bounded child process. `Err` with a short problem code.
async fn transcribe(
    state: &AppState,
    wav: &[u8],
) -> std::result::Result<(String, Usage), &'static str> {
    let audio_ms = (wav.len().saturating_sub(44) / 2 * 1000 / SAMPLE_RATE) as u64;
    let started = Instant::now();
    let model = match transcriber(state) {
        Transcriber::Off => return Err("no_transcriber"),
        Transcriber::Mock => {
            samples(wav).ok_or("invalid_audio")?;
            let usage = Usage {
                audio_ms,
                wall_ms: started.elapsed().as_millis() as u64,
                ..Default::default()
            };
            return Ok((mock_transcript(wav), usage));
        }
        Transcriber::Whistle(model) => model,
    };
    let exe = std::env::current_exe().map_err(|_| "no_executable")?;
    let limit = memory_limit();
    let mut command = tokio::process::Command::new(exe);
    command
        .args(["transcribe-audio", "--model", &model])
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::null())
        .kill_on_drop(true);
    // SAFETY: only async-signal-safe calls between fork and exec.
    unsafe {
        command.pre_exec(move || {
            libc::setpriority(libc::PRIO_PROCESS, 0, 19);
            let rlimit = libc::rlimit {
                rlim_cur: limit,
                rlim_max: limit,
            };
            libc::setrlimit(libc::RLIMIT_AS, &rlimit);
            Ok(())
        });
    }
    let mut child = command.spawn().map_err(|_| "spawn_failed")?;
    let mut stdin = child.stdin.take().ok_or("spawn_failed")?;
    let input = wav.to_vec();
    let writer = tokio::spawn(async move {
        use tokio::io::AsyncWriteExt;
        let _ = stdin.write_all(&input).await;
    });
    // Generous for one thread at the lowest priority, never unbounded.
    let timeout = Duration::from_secs((60 + audio_ms / 1000 * 2).min(480));
    let output = tokio::time::timeout(timeout, child.wait_with_output()).await;
    writer.abort();
    let output = match output {
        Err(_) => return Err("transcription_timeout"),
        Ok(Err(_)) => return Err("transcription_failed"),
        Ok(Ok(o)) if !o.status.success() => return Err("transcription_failed"),
        Ok(Ok(o)) => o,
    };
    let result: Value =
        serde_json::from_slice(&output.stdout).map_err(|_| "transcription_failed")?;
    let usage = Usage {
        audio_ms,
        wall_ms: started.elapsed().as_millis() as u64,
        cpu_ms: result["cpu_ms"].as_u64().unwrap_or(0),
        max_rss_kb: result["max_rss_kb"].as_u64().unwrap_or(0),
    };
    Ok((
        result["text"].as_str().unwrap_or_default().to_owned(),
        usage,
    ))
}

fn review(reason: &str) -> Verdict {
    Verdict {
        outcome: Outcome::Review,
        category: "none".into(),
        reason: reason.into(),
        violation: 0.0,
        provider: "server".into(),
        latency_ms: 0,
        calls: 0,
        paid_promotion: None,
        photo: None,
    }
}

/// The verdict on what the clip says: the normal public post text check, or allowed when the
/// clip has no recognisable speech (music, silence; its photos and text are checked as usual).
async fn judge(state: &AppState, text: &str) -> Result<Verdict> {
    if text.trim().is_empty() {
        let mut allowed = review("");
        allowed.outcome = Outcome::Allow;
        return Ok(allowed);
    }
    let mut verdict = crate::moderation_flow::check(state, "public_post", text, vec![]).await?;
    // A paid-promotion hint is about the post as a whole, asked from its text.
    verdict.paid_promotion = None;
    Ok(verdict)
}

/// Work off one queued clip. `Ok(false)` when the queue is empty.
pub async fn step(state: &AppState) -> Result<bool> {
    let job: Option<(String, Option<Value>, i32)> = sqlx::query_as(
        "UPDATE audio_moderation SET status='working', attempts=attempts+1, started_at=now()
         WHERE object_id=(SELECT object_id FROM audio_moderation
           WHERE (status='queued' AND next_attempt_at<=now())
              OR (status='working' AND started_at < now() - make_interval(mins => $1))
           ORDER BY created_at LIMIT 1 FOR UPDATE SKIP LOCKED)
         RETURNING object_id, manifest, attempts",
    )
    .bind(STALE_MINUTES as i32)
    .fetch_optional(&state.pool)
    .await?;
    let Some((object, manifest, attempts)) = job else {
        return Ok(false);
    };
    let wav = match &manifest {
        Some(m) => crate::media::decrypt_disclosed(state, m, MAX_PUBLIC_AUDIO_BYTES)
            .await
            .ok(),
        None => None,
    };
    let outcome = match wav {
        None => Err("unreadable_audio"),
        Some(wav) => transcribe(state, &wav).await,
    };
    let (verdict, usage, problem) = match outcome {
        Ok((text, usage)) => match judge(state, &text).await {
            // The transcript is dropped here: only the verdict is stored.
            Ok(v) => (Some(v), usage, None),
            Err(_) => (None, usage, Some("check_unavailable")),
        },
        Err(problem) => (None, Usage::default(), Some(problem)),
    };
    eprintln!(
        "audio moderation: {object} attempt {attempts}: {} audio {} ms, wall {} ms, cpu {} ms, peak {} kB",
        problem.unwrap_or("checked"),
        usage.audio_ms,
        usage.wall_ms,
        usage.cpu_ms,
        usage.max_rss_kb,
    );
    let verdict = match (verdict, problem) {
        (Some(v), _) => Some(v),
        // A clip that can never be transcribed here: a person listens instead.
        (None, Some("no_transcriber" | "invalid_audio" | "unreadable_audio")) => Some(review(
            "Its audio could not be checked automatically, so a person will review it.",
        )),
        (None, _) if attempts >= MAX_ATTEMPTS => Some(review(
            "Its audio could not be checked automatically, so a person will review it.",
        )),
        (None, _) => None,
    };
    let Some(verdict) = verdict else {
        // Try again later (the provider or the transcription failed this time).
        sqlx::query(
            "UPDATE audio_moderation SET status='queued', problem=$2,
               next_attempt_at=now() + make_interval(secs => $3) WHERE object_id=$1",
        )
        .bind(&object)
        .bind(problem)
        .bind((60 * attempts) as f64)
        .execute(&state.pool)
        .await?;
        return Ok(true);
    };
    let posts: Vec<String> = sqlx::query_scalar(
        "UPDATE audio_moderation SET status='done', manifest=NULL, verdict=$2, problem=$3,
           audio_ms=$4, wall_ms=$5, cpu_ms=$6, max_rss_kb=$7, done_at=now()
         WHERE object_id=$1 RETURNING post_ids",
    )
    .bind(&object)
    .bind(verdict.value())
    .bind(problem)
    .bind(usage.audio_ms as i32)
    .bind(usage.wall_ms as i32)
    .bind(usage.cpu_ms as i32)
    .bind(usage.max_rss_kb as i32)
    .fetch_optional(&state.pool)
    .await?
    .unwrap_or_default();
    for post in posts {
        // Decide the waiting post now (a post that moved on meanwhile is left as it is).
        if let Err(e) = crate::moderation_flow::moderate_post(state, &post).await {
            eprintln!("audio moderation: post {post} check failed: {}", e.detail);
        }
    }
    Ok(true)
}

/// The worker's loop: one clip at a time, idle polling every few seconds.
pub async fn run(state: AppState) {
    loop {
        match step(&state).await {
            Ok(true) => continue,
            Ok(false) => {}
            Err(e) => eprintln!("audio moderation failed: {}", e.detail),
        }
        tokio::time::sleep(Duration::from_secs(3)).await;
    }
}

/// Recent transcription resource use per minute of audio (admin numbers; no content).
pub async fn usage_report(state: &AppState) -> Result<Value> {
    let row: (i64, Option<f64>, Option<f64>, Option<f64>, Option<i32>) = sqlx::query_as(
        "SELECT count(*), sum(audio_ms)::float8, sum(wall_ms)::float8, sum(cpu_ms)::float8, max(max_rss_kb)
         FROM audio_moderation WHERE status='done' AND audio_ms > 0 AND cpu_ms > 0",
    )
    .fetch_one(&state.pool)
    .await?;
    let (jobs, audio, wall, cpu, peak) = row;
    let per_minute = |v: Option<f64>| match (v, audio) {
        (Some(v), Some(a)) if a > 0.0 => Some((v / a * 60_000.0).round() / 1000.0),
        _ => None,
    };
    Ok(json!({
        "jobs": jobs,
        "wall_seconds_per_audio_minute": per_minute(wall),
        "cpu_seconds_per_audio_minute": per_minute(cpu),
        "peak_memory_mb": peak.map(|kb| kb / 1024),
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn wav(data: &[u8]) -> Vec<u8> {
        let mut out = b"RIFF\0\0\0\0WAVEfmt ".to_vec();
        out.extend(16u32.to_le_bytes());
        out.extend(1u16.to_le_bytes());
        out.extend(1u16.to_le_bytes());
        out.extend(16_000u32.to_le_bytes());
        out.extend(32_000u32.to_le_bytes());
        out.extend(2u16.to_le_bytes());
        out.extend(16u16.to_le_bytes());
        out.extend(b"data");
        out.extend((data.len() as u32).to_le_bytes());
        out.extend(data);
        out
    }

    #[test]
    fn canonical_wav_only() {
        assert_eq!(samples(&wav(&[0, 0, 0, 0x40])).unwrap(), vec![0.0, 0.5]);
        let mut stereo = wav(&[0; 8]);
        stereo[22] = 2;
        assert!(samples(&stereo).is_none());
        assert!(samples(b"not audio").is_none());
    }

    #[test]
    fn mock_reads_the_embedded_text_only() {
        assert_eq!(
            mock_transcript(&wav(b"MOCKTEXT:hello there\0\0")),
            "hello there"
        );
        assert_eq!(mock_transcript(&wav(&[1, 2, 3, 4])), "");
    }
}
