import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";
import { account, cliDevice, signUp } from "./backend";
import { API_URL } from "../../playwright.real.config";
import { proofCaptions } from "./proof";

test("recorded post audio survives reload and is published through the encrypted media path", async ({ page }, info) => {
  test.setTimeout(180_000);
  test.skip(process.env.SOCIALHUB_E2B_CALL_BUDGET !== "1", "Requires the isolated database and worker");
  await page.addInitScript(() => {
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
      const oscillator = context.createOscillator();
      const stream = context.createMediaStreamDestination();
      oscillator.connect(stream);
      oscillator.start();
      return stream.stream;
    };
    window.__socialhubRoughTranscript = async () => ({ text: "The seedlings are ready.", language: "en" });
  });

  const member = account("postclip");
  await signUp(page, member);
  const cli = cliDevice();
  await cli.login(member.email);
  cli.run(["development-entitlement"]);
  await page.goto("/#posts");
  const captions = proofCaptions(info);
  captions.begin();
  const composer = page.locator("[data-post-composer]");
  await composer.getByRole("button", { name: "More", exact: true }).click();
  await page.getByRole("menuitem", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("dialog", { name: "Record audio clip" });
  await recorder.getByRole("button", { name: "Start recording" }).click();
  await expect(recorder).toContainText("0:02");
  await recorder.getByRole("button", { name: "Stop recording" }).click();
  const transcript = composer.getByRole("textbox", { name: "Transcript" });
  await expect(transcript).toHaveValue("The seedlings are ready.");
  captions.endStep("Record a clip and review its editable transcript.");
  await expect(composer.getByRole("checkbox", { name: "Include audio" })).toBeChecked();
  await expect.poll(() => page.evaluate(async () => new Promise<boolean>((resolve) => {
    const db = indexedDB.open("socialhub-post-draft");
    db.onsuccess = () => {
      const connection = db.result;
      const read = connection.transaction("drafts").objectStore("drafts").get("current");
      read.onsuccess = () => { resolve(!!read.result?.audio?.bytes); connection.close(); };
    };
    db.onerror = () => resolve(false);
  }))).toBe(true);
  await page.reload();
  await expect(transcript).toHaveValue("The seedlings are ready.");
  captions.endStep("The recording and transcript return after reloading the draft.");

  const caption = "An update from the garden.";
  await composer.getByRole("textbox", { name: "Your post" }).fill(caption);
  const bodies: Buffer[] = [];
  const requests: string[] = [];
  page.on("request", (request) => {
    const body = request.postDataBuffer();
    if (body && request.url().includes("/api/")) bodies.push(body);
  });
  const postButton = composer.getByRole("button", { name: "Post", exact: true });
  page.on("response", (response) => {
    if (!response.url().startsWith(API_URL)) return;
    requests.push(`${response.request().method()} ${new URL(response.url()).pathname} ${response.status()}`);
  });
  await postButton.hover();
  await page.mouse.down();
  const schedule = page.getByRole("dialog", { name: "Schedule post" });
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
  const player = page.locator(".post-audio").filter({ hasText: "The seedlings are ready." }).first();
  await expect(player.getByRole("button", { name: "Play audio clip" })).toBeVisible({ timeout: 30_000 });
  await expect(player.locator("audio")).toHaveJSProperty("paused", true);
  await player.getByRole("button", { name: "Play audio clip" }).click();
  await expect(player.getByRole("button", { name: "Pause audio clip" })).toBeVisible();
  expect(bodies.some((body) => body.includes("The seedlings are ready."))).toBe(false);
  expect(bodies.some((body) => body.includes("RIFF"))).toBe(false);
  expect(sql(`SELECT count(*) FROM post_media WHERE post_id='${result.id}'`)).toBe("1");
  captions.endStep("The feed plays the clip after a tap. The media and transcript travel encrypted.");
  await page.screenshot({ path: info.outputPath("post-audio-playback.png") });
  await captions.save();
});
