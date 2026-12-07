//! Sample the actual public video locally. Client-supplied poster frames are separate images
//! and cannot stand in for the video.
use crate::{moderation::Image, state::AppState};
use serde_json::Value;

#[cfg(target_os = "linux")]
mod linux {
    use super::*;
    use std::{fs::File, io::Seek, process::Stdio, time::Duration};
    use tokio::{io::AsyncReadExt, process::Command, sync::Semaphore};

    const MAX_VIDEO_BYTES: u64 = 300 * 1024 * 1024;
    const MAX_DURATION_SECS: f64 = 180.5;
    static VIDEO_SAMPLERS: Semaphore = Semaphore::const_new(1);

    pub(super) async fn sample(state: &AppState, manifest: &Value) -> Option<Vec<Image>> {
        let format = match manifest["mime"].as_str()? {
            "video/mp4" | "video/quicktime" => "mov",
            "video/webm" => "matroska",
            _ => return None,
        };
        let _slot = VIDEO_SAMPLERS.acquire().await.ok()?;
        let fd =
            rustix::fs::memfd_create("public-video-check", rustix::fs::MemfdFlags::CLOEXEC).ok()?;
        let mut file = tokio::fs::File::from_std(File::from(fd));
        tokio::time::timeout(
            Duration::from_secs(30),
            crate::media::write_disclosed(state, manifest, MAX_VIDEO_BYTES, &mut file),
        )
        .await
        .ok()?
        .ok()?;
        sample_file(file.into_std().await, format).await
    }

    pub(super) async fn sample_file(mut file: File, format: &str) -> Option<Vec<Image>> {
        let mut probe = command("ffprobe");
        probe.args([
            "-select_streams",
            "V:0",
            "-show_entries",
            "stream=duration:format=duration",
            "-of",
            "json",
        ]);
        input(&mut probe, &mut file, format)?;
        let metadata: Value = serde_json::from_slice(&output(probe).await?).ok()?;
        let stream = metadata.get("streams")?.as_array()?.first()?;
        let duration = [&stream["duration"], &metadata["format"]["duration"]]
            .into_iter()
            .filter_map(|value| value.as_str()?.parse::<f64>().ok())
            .find(|seconds| seconds.is_finite() && *seconds > 0.0);
        let seconds = match duration {
            Some(seconds) => seconds,
            None => packet_duration(&mut file, format).await?,
        };
        if seconds > MAX_DURATION_SECS {
            return None;
        }
        let positions: &[f64] = if seconds < 1.0 {
            &[0.0]
        } else {
            &[0.0, 0.25, 0.50, 0.75]
        };
        let mut frames = Vec::with_capacity(positions.len());
        for position in positions {
            let at = format!("{:.3}", position * seconds);
            let mut decode = command("ffmpeg");
            decode.args([
                "-nostdin",
                "-xerror",
                "-filter_threads",
                "1",
                "-threads",
                "1",
                "-ss",
                &at,
            ]);
            input(&mut decode, &mut file, format)?;
            decode.args([
                "-map",
                "0:V:0",
                "-an",
                "-sn",
                "-dn",
                "-frames:v",
                "1",
                "-vf",
                "scale=256:256:force_original_aspect_ratio=decrease",
                "-threads",
                "1",
                "-c:v",
                "png",
                "-f",
                "image2pipe",
                "pipe:1",
            ]);
            let bytes = output(decode).await?;
            frames.push(Image {
                mime: "image/png",
                bytes,
            });
        }
        Some(frames)
    }

    // Some WebM recorders omit the duration from the header. Derive it from video packet
    // timestamps without decoding the entire file.
    async fn packet_duration(file: &mut File, format: &str) -> Option<f64> {
        let mut probe = command("ffprobe");
        probe.args([
            "-select_streams",
            "V:0",
            "-show_entries",
            "packet=pts_time,duration_time",
            "-of",
            "csv=p=0",
        ]);
        input(&mut probe, file, format)?;
        let packets = output(probe).await?;
        let mut first = f64::INFINITY;
        let mut last = f64::NEG_INFINITY;
        for line in std::str::from_utf8(&packets).ok()?.lines() {
            let mut columns = line.split(',');
            let time = columns.next().and_then(|value| value.parse::<f64>().ok());
            let duration = columns.next().and_then(|value| value.parse::<f64>().ok());
            if let Some(time) = time.filter(|time| time.is_finite()) {
                let duration = duration
                    .filter(|d| d.is_finite() && *d >= 0.0)
                    .unwrap_or(0.0);
                first = first.min(time);
                last = last.max(time + duration);
            }
        }
        (first.is_finite() && last.is_finite()).then_some((last - first).max(0.001))
    }

    fn command(binary: &str) -> Command {
        let mut command = Command::new(binary);
        command
            .env_clear()
            .env("PATH", "/usr/local/bin:/usr/bin:/bin")
            .args(["-v", "error", "-max_alloc", "67108864"])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true);
        command
    }

    fn input(command: &mut Command, file: &mut File, format: &str) -> Option<()> {
        file.rewind().ok()?;
        command.stdin(Stdio::from(file.try_clone().ok()?)).args([
            "-protocol_whitelist",
            "fd",
            "-f",
            format,
            "-i",
            "fd:",
        ]);
        Some(())
    }

    async fn output(mut command: Command) -> Option<Vec<u8>> {
        const MAX_OUTPUT: u64 = 512 * 1024;
        tokio::time::timeout(Duration::from_secs(8), async {
            let mut child = command.spawn().ok()?;
            let mut stdout = Vec::new();
            child
                .stdout
                .take()?
                .take(MAX_OUTPUT + 1)
                .read_to_end(&mut stdout)
                .await
                .ok()?;
            if stdout.is_empty() || stdout.len() as u64 > MAX_OUTPUT {
                return None;
            }
            child.wait().await.ok()?.success().then_some(stdout)
        })
        .await
        .ok()?
    }
}

pub(crate) async fn sample(state: &AppState, manifest: &Value) -> Option<Vec<Image>> {
    #[cfg(target_os = "linux")]
    return linux::sample(state, manifest).await;

    #[cfg(not(target_os = "linux"))]
    {
        let _ = (state, manifest);
        None
    }
}
