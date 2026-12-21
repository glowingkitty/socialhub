import { execFileSync } from "node:child_process";
import { expect, test, type Page } from "@playwright/test";
import { account, cliDevice, signUp } from "./backend";
import { API_URL } from "../../playwright.real.config";
import { openSettings } from "../settings";

const notice = "Anyone can hear and download this audio, and voices can be copied by AI.";
const spoken = "The seedlings are ready.";

const sql = (statement: string) => execFileSync("psql", [
  "-h", "127.0.0.1", "-p", "5457", "-U", "socialhub", "-d", "socialhub",
  "-v", "ON_ERROR_STOP=1", "-tA", "-c", statement,
], { env: { ...process.env, PGPASSWORD: "development-only-socialhub" } }).toString().trim();

async function recordClip(page: Page) {
  const composer = page.locator("[data-post-composer]");
  await composer.getByRole("button", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("region", { name: "Record audio clip" });
  await expect(recorder).toContainText("0:02");
  await recorder.getByRole("button", { name: "Done", exact: true }).click();
  await expect(composer.getByRole("textbox", { name: "Your post" })).toHaveValue(spoken, { timeout: 90_000 });
}

async function postAndWait(page: Page, text: string, answer?: "Post with audio" | "Post transcript only") {
  const composer = page.locator("[data-post-composer]");
  await composer.getByRole("textbox", { name: "Your post" }).fill(`${text}\n\n${spoken}`);
  const created = page.waitForResponse((r) => r.url() === API_URL + "/posts" && r.request().method() === "POST");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Audio for Everyone", exact: true });
  if (answer) {
    await expect(sheet).toContainText(notice);
    await sheet.getByRole("button", { name: answer }).click();
  }
  const result = await (await created).json();
  if (!answer) await expect(sheet).toHaveCount(0);
  return result.id as string;
}

test("public post audio: asked once, remembered, reset in Settings, and checked by the server", async ({ page }) => {
  test.setTimeout(240_000);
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
  const cli = cliDevice();
  await cli.login(member.email);
  cli.run(["development-entitlement"]);
  await page.goto("/#posts");
  const form = page.getByRole("form", { name: "Create a post" });
  const audience = form.getByRole("button", { name: /^Audience:/ });
  await audience.click();
  await page.getByRole("dialog", { name: "Choose audience" }).getByRole("button", { name: "Everyone", exact: true }).click();
  await expect(audience).toHaveAccessibleName(/Everyone/);

  // First time: the sheet. Transcript only drops the clip and keeps the post text.
  await recordClip(page);
  const first = await postAndWait(page, "Garden notes", "Post transcript only");
  expect(sql(`SELECT count(*) FROM post_media WHERE post_id='${first}'`)).toBe("0");
  expect(sql(`SELECT payload::jsonb->>'text' FROM posts WHERE id='${first}'`)).toContain(spoken);

  // Remembered: the next public clip posts as a transcript without asking.
  await recordClip(page);
  const second = await postAndWait(page, "More garden notes");
  expect(sql(`SELECT count(*) FROM post_media WHERE post_id='${second}'`)).toBe("0");

  // Settings → Privacy → Ask me again.
  const menu = await openSettings(page, "Privacy and security");
  const setting = menu.getByRole("group", { name: "Audio in posts for Everyone" });
  await expect(setting).toContainText("You chose to post only the transcript to Everyone.");
  await setting.getByRole("button", { name: "Ask me again" }).click();
  await expect(setting).toContainText("You’ll be asked the first time you post audio to Everyone.");
  await page.keyboard.press("Escape");
  await page.goto("/#posts");

  // Asked again; with audio the post waits for the server's own transcript check, then publishes.
  await recordClip(page);
  const third = await postAndWait(page, "Listen to the garden", "Post with audio");
  expect(sql(`SELECT count(*) FROM post_media WHERE post_id='${third}'`)).toBe("1");
  await expect.poll(() => sql(`SELECT status FROM posts WHERE id='${third}'`), { timeout: 60_000 }).toBe("published");
  // Only the verdict is kept for the clip, no manifest or text.
  expect(sql(`SELECT count(*) FROM audio_moderation WHERE status='done' AND manifest IS NULL AND verdict IS NOT NULL`)).not.toBe("0");
  await page.reload();
  await expect(page.locator(".post-audio").first().getByRole("button", { name: "Play audio clip" })).toBeVisible({ timeout: 30_000 });
});
