import { plaintextAt } from "../at-rest";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { writeFile } from "node:fs/promises";
import { expect, test } from "@playwright/test";
import QRCode from "qrcode";
import { account, cliDevice, signUp } from "./backend";
import { API_URL } from "../../playwright.real.config";
import { proofCaptions } from "./proof";

test("recorded post audio survives reload and is published through the encrypted media path", async ({ page }, info) => {
  test.setTimeout(180_000);
  test.skip(process.env.SOCIALHUB_E2B_CALL_BUDGET !== "1", "Requires the isolated database and worker");
  const voiceFile = process.env.SOCIALHUB_PROOF_SPEECH;
  const speech = voiceFile ? readFileSync(voiceFile).toString("base64") : "";
  const started = Date.now();
  const captions = proofCaptions(info);
  await page.addInitScript((speech) => {
    const coreErrors: string[] = [];
    Object.assign(window, { __postAudioCoreErrors: coreErrors });
    const OriginalWorker = window.Worker;
    window.Worker = class extends OriginalWorker {
      constructor(...args: ConstructorParameters<typeof Worker>) {
        super(...args);
        this.addEventListener("message", ({ data }) => {
          if (data?.ok === false && typeof data.error === "string") coreErrors.push(data.error);
        });
      }
    };
    const nativeMic = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.audio) return nativeMic(constraints);
      const context = new AudioContext();
      const stream = context.createMediaStreamDestination();
      if (speech) {
        await context.resume();
        const bytes = Uint8Array.from(atob(speech), (char) => char.charCodeAt(0));
        const source = context.createBufferSource();
        source.buffer = await context.decodeAudioData(bytes.buffer);
        source.loop = true;
        source.connect(stream);
        source.start();
      } else {
        const source = context.createOscillator();
        source.connect(stream);
        source.start();
      }
      return stream.stream;
    };
    if (!speech) window.__socialhubRoughTranscript = async () => ({ text: "The seedlings are ready.", language: "en" });
  }, speech);

  const member = account("postclip");
  await signUp(page, member);
  const cli = cliDevice();
  await cli.login(member.email);
  cli.run(["development-entitlement"]);
  await page.goto("/#posts");
  captions.begin();
  const composer = page.locator("[data-post-composer]");
  await composer.locator("input[data-post-attachment]").setInputFiles({
    name: "garden.png", mimeType: "image/png", buffer: await QRCode.toBuffer("garden", { width: 320 }),
  });
  await expect(composer.locator(".composer-media-preview").first()).toBeVisible();
  captions.endStep("Attach a photo while leaving the microphone available.");
  await composer.getByRole("button", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("region", { name: "Record audio clip" });
  await expect(recorder).toContainText(speech ? "0:05" : "0:02");
  await recorder.getByRole("button", { name: "Done", exact: true }).click();
  const transcript = composer.getByRole("textbox", { name: "Your post" });
  await expect(transcript).toHaveValue(speech ? /\S/ : "The seedlings are ready.", { timeout: 90_000 });
  const spoken = await transcript.inputValue();
  await expect(composer.getByRole("slider", { name: "Voice message position" })).toBeVisible();
  captions.endStep("Record a clip and review its editable transcript.");
  await expect(composer.getByRole("button", { name: "Remove audio clip" })).toBeVisible();
  // The draft (with the clip) is kept sealed: one sealed row, and its transcript nowhere in clear.
  await expect.poll(() => page.evaluate(async () => new Promise<boolean>((resolve) => {
    const db = indexedDB.open("socialhub-post-draft-v2");
    db.onsuccess = () => {
      const connection = db.result;
      if (!connection.objectStoreNames.contains("items")) { connection.close(); resolve(false); return; }
      const read = connection.transaction("items").objectStore("items").get("current");
      read.onsuccess = () => { resolve(!!read.result?.blob?.data?.byteLength); connection.close(); };
    };
    db.onerror = () => resolve(false);
  }))).toBe(true);
  expect(await plaintextAt(page, spoken)).toEqual([]);
  await page.reload();
  await expect(transcript).toHaveValue(spoken);
  captions.endStep("The recording and transcript return after reloading the draft.");

  const caption = `An update from the garden.\n\n${spoken}`;
  await transcript.fill(caption);
  const bodies: Buffer[] = [];
  const requests: string[] = [];
  page.on("request", (request) => {
    const body = request.postDataBuffer();
    if (body && request.url().includes("/api/")) bodies.push(body);
  });
  const postButton = composer.getByRole("button", { name: "Post", exact: true });
  page.on("response", (response) => {
    if (!response.url().startsWith(API_URL)) return;
    const path = new URL(response.url()).pathname;
    if (/\/(media|posts|audiences)(\/|$)/.test(path)) {
      requests.push(`${response.request().method()} ${path} ${response.status()}`);
    }
  });
  await postButton.hover();
  await page.mouse.down();
  const schedule = page.getByRole("dialog", { name: "Schedule post", exact: true });
  await expect(schedule).toBeVisible();
  await page.mouse.up();
  const request = page.waitForResponse((response) =>
    response.url() === API_URL + "/posts" && response.request().method() === "POST");
  await schedule.getByRole("button", { name: "Schedule", exact: true }).click();
  const result = await (await request.catch(async (cause) => {
    const coreErrors = await page.evaluate(() => (window as Window & { __postAudioCoreErrors?: string[] }).__postAudioCoreErrors);
    throw new Error(`Schedule request missing. Core errors: ${JSON.stringify(coreErrors)}. Responses: ${requests.join(", ")}`, { cause });
  })).json();
  expect(result.status).toBe("scheduled");
  expect(result.id).toMatch(/^[a-f0-9-]{36}$/);
  // Scheduled: the sheets close with a notice of when it goes out; the list is under + (owner, build 14).
  await expect(page.getByText(/^Scheduled for /)).toBeVisible();
  const composerTools = page.getByRole("form", { name: "Create a post" }).getByRole("group", { name: "Post attachments and audience" });
  await composerTools.locator(".composer-action-toggle").click();
  await composerTools.getByRole("button", { name: "Scheduled posts" }).click();
  await expect(page.getByRole("dialog", { name: "Scheduled posts" }).getByText(caption)).toBeVisible();
  await page.screenshot({ path: info.outputPath("scheduled-post-audio.png") });
  captions.endStep("Schedule the post with its audio and encrypted transcript.");

  const sql = (statement: string) => execFileSync("psql", [
    "-h", "127.0.0.1", "-p", "5457", "-U", "socialhub", "-d", "socialhub",
    "-v", "ON_ERROR_STOP=1", "-tA", "-c", statement,
  ], { env: { ...process.env, PGPASSWORD: "development-only-socialhub" } }).toString().trim();
  sql(`UPDATE posts SET scheduled_at=now()-interval '2 seconds' WHERE id='${result.id}'`);
  await expect.poll(() => sql(`SELECT status FROM posts WHERE id='${result.id}'`), { timeout: 45_000 }).toBe("published");
  await page.reload();
  const player = page.locator("[data-pinned-post]").filter({ hasText: spoken }).locator(".post-audio").first();
  await expect(player.getByRole("button", { name: "Play audio clip" })).toBeVisible({ timeout: 30_000 });
  await expect(player.locator("audio")).toHaveJSProperty("paused", true);
  await expect(player.getByRole("slider", { name: "Voice message position" })).toBeVisible();
  const audio = player.locator("audio");
  if (speech) {
    await audio.evaluate((element: HTMLAudioElement & {
      captureStream(): MediaStream;
      proof?: Promise<{ at: number; bytes: number[] }>;
    }) => {
      element.proof = new Promise((resolve, reject) => {
        element.addEventListener("playing", () => {
          const stream = new MediaStream(element.captureStream().getAudioTracks());
          const recorder = new MediaRecorder(stream, { mimeType: "audio/webm" });
          const at = Date.now();
          recorder.onerror = () => reject(new Error("Browser audio recording failed"));
          recorder.ondataavailable = async ({ data }) => {
            resolve({ at, bytes: [...new Uint8Array(await data.arrayBuffer())] });
          };
          recorder.start();
          element.addEventListener("ended", () => recorder.stop(), { once: true });
        }, { once: true });
      });
    });
  }
  await player.getByRole("button", { name: "Play audio clip" }).click();
  await expect(player.getByRole("button", { name: "Pause audio clip" })).toBeVisible();
  await expect.poll(() => audio.evaluate((element: HTMLAudioElement) => element.currentTime)).toBeGreaterThan(0);
  expect(bodies.some((body) => body.includes(spoken))).toBe(false);
  expect(bodies.some((body) => body.includes("RIFF"))).toBe(false);
  // The photo travels as three encrypted objects (file, preview, feed size); the clip is the fourth.
  expect(sql(`SELECT count(*) FROM post_media WHERE post_id='${result.id}'`)).toBe("4");
  captions.endStep("The feed plays the clip after a tap. The media and transcript travel encrypted.");
  await page.screenshot({ path: info.outputPath("post-audio-playback.png") });
  if (speech) {
    const clip = await audio.evaluate((element: HTMLAudioElement & {
      proof?: Promise<{ at: number; bytes: number[] }>;
    }) => element.proof!);
    await writeFile(info.outputPath("browser-audio.webm"), Uint8Array.from(clip.bytes));
    await writeFile(info.outputPath("browser-audio.start"), String(clip.at - started));
  }
  await captions.save();
});
