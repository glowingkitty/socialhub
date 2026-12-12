// Proof for Discord pushes (AGENTS.md "Proof on Discord"): real Playwright screenshots and short
// screen recordings of a changed web flow at phone (390×844) and desktop (1440×900) sizes.
//
//   node frontend/scripts/proof-capture.mjs --name chat-swipe --hash chats \
//        [--steps frontend/scripts/proof-steps/chat-swipe.mjs] [--base http://127.0.0.1:5187/] \
//        [--path /dev/preview/Component?chrome=0] [--devices phone,laptop] [--theme light|dark]
//        [--browser chromium|webkit] [--fake-camera]
//
// Writes test-results/discord-proof/<name>/<name>-<device>.png (final state) and
// <name>-<device>.mp4 (the whole interaction, H.264), and prints them as --attach arguments for
// scripts/discord-notify.sh. A steps module exports `default async (page, { device, width, height })`
// that drives the flow at human speed (motion is on: the recording shows the real animation).
// Needs a running app (pnpm --dir frontend dev) or --base with a preview/production URL.
import { chromium, webkit } from "@playwright/test";
import { mkdir, rm, rename, writeFile } from "node:fs/promises";
import { spawnSync } from "node:child_process";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { fakeCameraArgs, fakeCameraFile } from "./fake-camera.mjs";

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const index = args.indexOf(`--${name}`);
  return index >= 0 ? args[index + 1] : fallback;
};
const name = option("name");
if (!name || !/^[a-z0-9-]+$/.test(name)) throw new Error("--name <kebab-case> is required");
const base = option("base", "http://127.0.0.1:5187/");
const pagePath = option("path");
const hash = option("hash", "people");
const theme = option("theme", "light");
const stepsPath = option("steps");
const devices = {
  phone: { width: 390, height: 844, isMobile: true, hasTouch: true, deviceScaleFactor: 2 },
  laptop: { width: 1440, height: 900, isMobile: false, hasTouch: false, deviceScaleFactor: 1 },
};
const wanted = option("devices", "phone,laptop").split(",");
const out = path.resolve(process.cwd().endsWith("frontend") ? "test-results/discord-proof" : "frontend/test-results/discord-proof", name);
await rm(out, { recursive: true, force: true });
await mkdir(out, { recursive: true });
const steps = stepsPath ? (await import(pathToFileURL(path.resolve(stepsPath)).href)).default : null;
const timestamp = (ms) => new Date(Math.max(0, Math.round(ms))).toISOString().slice(11, 23);

// webkit: Safari's engine, for iOS Safari proof (with the mobile/touch phone context below).
// --fake-camera: Chromium's fake capture device (needs the full Chromium build) with camera and
// microphone allowed, for flows that open the camera.
const fakeCamera = args.includes("--fake-camera");
const browser = await (option("browser", "chromium") === "webkit" ? webkit : chromium).launch(
  fakeCamera ? { channel: "chromium", args: fakeCameraArgs(fakeCameraFile("proof-camera", "SocialHub")) } : {});
const files = [];
try {
  for (const device of wanted) {
    const size = devices[device];
    if (!size) throw new Error(`unknown device ${device}`);
    const videoDir = path.join(out, `video-${device}`);
    const context = await browser.newContext({
      viewport: { width: size.width, height: size.height },
      deviceScaleFactor: size.deviceScaleFactor,
      isMobile: size.isMobile,
      hasTouch: size.hasTouch,
      colorScheme: theme,
      permissions: fakeCamera ? ["camera", "microphone"] : [],
      reducedMotion: "no-preference",
      recordVideo: { dir: videoDir, size: { width: size.width, height: size.height } },
    });
    // On a shared server every account the capture creates is a test account: hidden from real
    // people and erased by the worker a day later (docs/specs/test-accounts.md).
    if (!/^https?:\/\/(127\.0\.0\.1|localhost)[:/]/.test(base)) {
      // The server's secret when set (docs/specs/test-accounts.md); `1` works on development servers only.
      const marker = process.env.SOCIALHUB_TEST_ACCOUNT_SECRET || "1";
      await context.addInitScript((value) => localStorage.setItem("socialhub-test-account", value), marker);
    }
    const page = await context.newPage();
    const started = performance.now();
    const captions = [];
    const caption = (text) => captions.push({ text, ms: performance.now() - started });
    const url = pagePath ? new URL(pagePath, base) : new URL(base);
    url.searchParams.set("theme", theme);
    url.hash = hash;
    await page.goto(url.href);
    await page.waitForLoadState("networkidle").catch(() => {});
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(700);
    const checkpoint = async (state) => {
      if (!/^[a-z0-9-]+$/.test(state)) throw new Error("Checkpoint needs a kebab-case name.");
      const shot = path.join(out, `${name}-${device}-${state}.png`);
      await page.screenshot({ path: shot, scale: "css" });
      files.push(shot);
    };
    const audioClips = [];
    const armAudio = async (selector) => {
      await page.evaluate((selector) => {
        window.__proofAudio = new Promise((resolve, reject) => {
          function begin(event) {
            const element = event.target;
            if (!(element instanceof HTMLMediaElement) || !element.matches(selector)) return;
            document.removeEventListener("playing", begin, true);
            try {
              const stream = element.captureStream();
              const audio = new MediaStream(stream.getAudioTracks());
              const recorder = new MediaRecorder(audio, { mimeType: "audio/webm" });
              const startedAt = performance.timeOrigin + performance.now();
              const pieces = [];
              recorder.ondataavailable = ({ data }) => pieces.push(data);
              recorder.onerror = () => reject(new Error("Browser audio recording failed"));
              recorder.onstop = () => {
                const reader = new FileReader();
                reader.onload = () => resolve({ startedAt, base64: reader.result.split(",")[1] });
                reader.onerror = reject;
                reader.readAsDataURL(new Blob(pieces, { type: "audio/webm" }));
              };
              recorder.start();
              element.addEventListener("ended", () => { if (recorder.state === "recording") recorder.stop(); }, { once: true });
            } catch (error) { reject(error); }
          }
          document.addEventListener("playing", begin, true);
        });
      }, selector);
      return async () => {
        const clip = await page.evaluate(() => window.__proofAudio);
        audioClips.push({ base64: clip.base64, delay: Math.max(0, Math.round(clip.startedAt - (performance.timeOrigin + started))) });
      };
    };
    // Sounds made with Web Audio (call tones): everything connected to a context's speakers is
    // also recorded, from the first sound until the returned function is called.
    const armWebAudio = async () => {
      await page.evaluate(() => {
        const original = AudioNode.prototype.connect;
        const taps = new WeakMap();
        window.__proofWebAudio = { pieces: [], startedAt: 0, recorder: null };
        AudioNode.prototype.connect = function (target, ...rest) {
          const result = original.call(this, target, ...rest);
          if (target instanceof AudioDestinationNode) {
            const ctx = this.context;
            let tap = taps.get(ctx);
            if (!tap) {
              tap = ctx.createMediaStreamDestination();
              taps.set(ctx, tap);
              const state = window.__proofWebAudio;
              if (!state.recorder) {
                state.recorder = new MediaRecorder(tap.stream, { mimeType: "audio/webm" });
                state.startedAt = performance.timeOrigin + performance.now();
                state.recorder.ondataavailable = ({ data }) => state.pieces.push(data);
                state.recorder.start();
              }
            }
            original.call(this, tap);
          }
          return result;
        };
      });
      return async () => {
        const clip = await page.evaluate(() => new Promise((resolve, reject) => {
          const state = window.__proofWebAudio;
          if (!state?.recorder) return resolve(null);
          state.recorder.onstop = () => {
            const reader = new FileReader();
            reader.onload = () => resolve({ startedAt: state.startedAt, base64: reader.result.split(",")[1] });
            reader.onerror = reject;
            reader.readAsDataURL(new Blob(state.pieces, { type: "audio/webm" }));
          };
          state.recorder.stop();
        }));
        if (clip) audioClips.push({ base64: clip.base64, delay: Math.max(0, Math.round(clip.startedAt - (performance.timeOrigin + started))) });
      };
    };
    if (steps) await steps(page, { device, ...size, caption, checkpoint, armAudio, armWebAudio });
    await page.waitForTimeout(600);
    const shot = path.join(out, `${name}-${device}.png`);
    await page.screenshot({ path: shot, scale: "css" });
    files.push(shot);
    const video = page.video();
    await context.close(); // finalises the recordings
    if (!video) throw new Error("The walkthrough page did not record video.");
    const webm = await video.path();
    const mp4 = path.join(out, `${name}-${device}.mp4`);
    const inputs = [];
    const filters = [];
    for (const [index, clip] of audioClips.entries()) {
      const file = path.join(videoDir, `audio-${index}.webm`);
      await writeFile(file, Buffer.from(clip.base64, "base64"));
      inputs.push("-i", file);
      filters.push(`[${index + 1}:a]adelay=${clip.delay}:all=1[a${index}]`);
    }
    const audio = filters.length ? ["-filter_complex",
      [...filters, `${audioClips.map((_, i) => `[a${i}]`).join("")}amix=inputs=${filters.length}:normalize=0[audio]`].join(";"),
      "-map", "0:v", "-map", "[audio]", "-c:a", "aac"] : ["-an"];
    const encoded = spawnSync("ffmpeg", ["-loglevel", "error", "-y", "-i", webm, ...inputs, ...audio, "-c:v", "libx264",
      "-preset", "veryfast", "-crf", "28", "-pix_fmt", "yuv420p", "-movflags", "+faststart", mp4], { stdio: "inherit" });
    let recording = mp4;
    if (encoded.status !== 0) {
      recording = path.join(out, `${name}-${device}.webm`);
      await rename(webm, recording);
    }
    files.push(recording);
    if (captions.length) {
      const probe = spawnSync("ffprobe", ["-v", "error", "-show_entries", "format=duration",
        "-of", "csv=p=0", recording], { encoding: "utf8" });
      const ended = Number(probe.stdout) * 1000;
      if (probe.status !== 0 || !Number.isFinite(ended) || ended <= 0) throw new Error(`Cannot read duration of ${recording}`);
      const cues = captions.flatMap(({ text, ms }, index) => {
        const until = Math.min(captions[index + 1]?.ms ?? ended, ended);
        return until > ms ? `${timestamp(ms)} --> ${timestamp(until)}\n${text}` : [];
      });
      await writeFile(path.join(out, `${name}-${device}.vtt`), `WEBVTT\n\n${cues.join("\n\n")}\n`);
    } else {
      await rm(videoDir, { recursive: true, force: true });
    }
  }
} finally {
  await browser.close();
}
console.log(files.map((file) => `--attach ${path.relative(process.cwd(), file)}`).join(" "));
