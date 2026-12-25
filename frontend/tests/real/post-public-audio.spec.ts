import { execFileSync } from "node:child_process";
import { expect, test, type Page } from "@playwright/test";
import { account, cliDevice, entitle, signUp } from "./backend";
import { API_URL } from "../../playwright.real.config";
import { chooseAudience } from "../post-composer";
import { closeSettings, openSettings } from "../settings";
import { inNewLook } from "../refined";

const notice = "Anyone can hear and download this audio, and voices can be copied by AI.";
const spoken = "The seedlings are ready.";

const sql = (statement: string) => execFileSync("psql", [
  "-h", "127.0.0.1", "-p", "5457", "-U", "socialhub", "-d", "socialhub",
  "-v", "ON_ERROR_STOP=1", "-tA", "-c", statement,
], { env: { ...process.env, PGPASSWORD: "development-only-socialhub" } }).toString().trim();

/** Writes a note, then records: the spoken words join the post's own text, below the note. */
async function recordClip(page: Page, note: string) {
  const composer = page.locator("[data-post-composer]");
  const text = composer.getByRole("textbox", { name: "Your post" });
  await text.fill(note);
  await composer.getByRole("button", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("region", { name: "Record audio clip" });
  await expect(recorder).toContainText("0:02");
  await recorder.getByRole("button", { name: "Done", exact: true }).click();
  await expect(text).toHaveValue(`${note}\n\n${spoken}`, { timeout: 90_000 });
  // The clip itself is attached too, so posting has audio to ask about.
  await expect(composer.getByRole("button", { name: "Play audio clip" })).toBeVisible();
}

async function postAndWait(page: Page, answer?: "Post with audio" | "Post transcript only") {
  const composer = page.locator("[data-post-composer]");
  let sent = 0;
  const count = (r: { url(): string; method(): string }) => { if (r.url() === API_URL + "/posts" && r.method() === "POST") sent += 1; };
  page.on("request", count);
  const created = page.waitForResponse((r) => r.url() === API_URL + "/posts" && r.request().method() === "POST");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Audio for Everyone", exact: true });
  if (answer) {
    await expect(sheet).toContainText(notice);
    // Nothing is posted before the answer.
    expect(sent).toBe(0);
    await sheet.getByRole("button", { name: answer }).click();
  }
  const response = await created;
  const result = await response.json();
  await expect(sheet).toHaveCount(0);
  page.off("request", count);
  const body = response.request().postDataJSON() as { header: { visibility: string }; payload: { text: string; media?: { mime: string }[] } };
  expect(body.header.visibility).toBe("public");
  return { id: result.id as string, payload: body.payload };
}

/** What anyone without an account gets for a post: its text, its media list and the clip's own address. */
async function publicView(page: Page, id: string) {
  const url = `${API_URL}/public/posts/${id}`;
  await expect.poll(async () => (await page.request.get(url)).status(), { timeout: 60_000 }).toBe(200);
  const post = await (await page.request.get(url)).json() as { text: string; media: { mime: string }[] };
  const clip = await page.request.get(`${url}/media/0/full`);
  return { text: post.text, media: post.media.map(({ mime }) => mime), clip: clip.status(), type: clip.headers()["content-type"] };
}

/** A post that was sent as a transcript: no audio leaves with it, is stored with it or reaches others. */
async function expectTranscriptOnly(page: Page, post: Awaited<ReturnType<typeof postAndWait>>, note: string) {
  const text = `${note}\n\n${spoken}`;
  expect(post.payload.text).toBe(text);
  expect(post.payload.media ?? []).toEqual([]);
  expect(JSON.stringify(post.payload)).not.toContain("audio/");
  expect(sql(`SELECT count(*) FROM post_media WHERE post_id='${post.id}'`)).toBe("0");
  expect(sql(`SELECT payload::jsonb->>'text' FROM posts WHERE id='${post.id}'`)).toBe(text);
  const seen = await publicView(page, post.id);
  expect(seen).toMatchObject({ text, media: [] });
  expect(seen.clip).toBeGreaterThanOrEqual(400);
}

test("public post audio: asked once, remembered, reset in Settings, and checked by the server", async ({ page, browser }, info) => {
  test.setTimeout(360_000);
  test.skip(process.env.SOCIALHUB_E2B_CALL_BUDGET !== "1", "Requires the isolated database and worker");
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const context = new AudioContext();
      const stream = context.createMediaStreamDestination();
      const tone = context.createOscillator();
      tone.connect(stream);
      tone.start();
      return stream.stream;
    };
    Object.assign(window, { __socialhubRoughTranscript: async () => ({ text: "The seedlings are ready.", language: "en" }) });
  });
  const member = account("publicclip");
  await signUp(page, member);
  await entitle(member);
  await page.goto("/#posts");
  const form = page.getByRole("form", { name: "Create a post" });
  await chooseAudience(form, "Everyone");

  // First time: the sheet. Transcript only drops the clip; its transcript is in the text.
  await recordClip(page, "Planted the beans");
  await page.screenshot({ path: info.outputPath("1-transcript-in-the-text.png") });
  const first = await postAndWait(page, "Post transcript only");
  await expectTranscriptOnly(page, first, "Planted the beans");

  // Remembered: the next public clip posts as a transcript without asking.
  await recordClip(page, "Watered the peas");
  const second = await postAndWait(page);
  await expectTranscriptOnly(page, second, "Watered the peas");

  // Settings → Privacy → Ask me again.
  const menu = await openSettings(page, "Privacy and security");
  const refined = await inNewLook(page);
  // The refined design keeps the answer on a row; the sentence and the reset are in the row's sheet.
  const row = menu.getByTestId("public-audio-setting");
  const setting = refined ? page.getByRole("dialog", { name: "Audio in posts for Everyone", exact: true })
    : menu.getByRole("group", { name: "Audio in posts for Everyone" });
  if (refined) {
    await expect(row).toContainText("Transcript");
    await row.click();
  }
  await expect(setting).toContainText("You chose to post only the transcript to Everyone.");
  await setting.getByRole("button", { name: "Ask me again" }).click();
  if (refined) {
    await expect(setting).toHaveCount(0);
    await expect(row).toContainText("Ask each time");
    await row.click();
  }
  await expect(setting).toContainText("You’ll be asked the first time you post audio to Everyone.");
  if (refined) {
    await page.keyboard.press("Escape");
    await expect(setting).toHaveCount(0);
  }
  await closeSettings(page);
  await page.goto("/#posts");

  // Asked again; with audio the post waits for the server's own transcript check, then publishes.
  await recordClip(page, "Listen to the garden");
  const { id: third, payload } = await postAndWait(page, "Post with audio");
  expect(payload.media?.map(({ mime }) => mime)).toEqual(["audio/wav"]);
  expect(sql(`SELECT count(*) FROM post_media WHERE post_id='${third}'`)).toBe("1");
  await expect.poll(() => sql(`SELECT status FROM posts WHERE id='${third}'`), { timeout: 60_000 }).toBe("published");
  // Only the verdict is kept for the clip, no manifest or text.
  expect(sql(`SELECT count(*) FROM audio_moderation WHERE status='done' AND manifest IS NULL AND verdict IS NOT NULL`)).not.toBe("0");
  // The same look from outside does find a clip that was meant to be heard.
  expect(await publicView(page, third)).toEqual({ text: `Listen to the garden\n\n${spoken}`, media: ["audio/wav"], clip: 200, type: "audio/wav" });
  await page.reload();
  await expect(page.locator(".post-audio").first().getByRole("button", { name: "Play audio clip" })).toBeVisible({ timeout: 30_000 });

  // A second person who follows the author: the two transcripts as text only, the third post with its clip.
  const context = await browser.newContext();
  try {
    const other = await context.newPage();
    const listener = account("publiclistener");
    await signUp(other, listener);
    await entitle(listener);
    const follower = cliDevice();
    await follower.login(listener.email);
    const found = follower.run(["people", "--query", member.username]) as { people: { id: string; username: string }[] };
    follower.run(["follow", found.people.find(({ username }) => username === member.username)!.id]);
    await other.goto("/#posts");
    const seen = (note: string) => other.locator("article").filter({ hasText: note }).first();
    await expect(seen("Listen to the garden").getByRole("button", { name: "Play audio clip" })).toBeVisible({ timeout: 30_000 });
    for (const note of ["Planted the beans", "Watered the peas"]) {
      await expect(seen(note)).toContainText(spoken, { timeout: 30_000 });
      await expect(seen(note).locator(".post-audio, audio")).toHaveCount(0);
    }
    await other.screenshot({ path: info.outputPath("2-second-person.png") });
  } finally {
    await context.close();
  }
});
