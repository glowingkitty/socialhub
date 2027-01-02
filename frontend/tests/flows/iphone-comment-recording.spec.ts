import { expect, test } from "../refined";
import type { Page } from "@playwright/test";
import { answerLate, liveTracks, plan, stubMicrophone, type MicPlan } from "../recording-stubs";

/**
 * A recording never keeps you in the comments (Marco, 25 Dec 2026: "once I started an audio
 * recording, I cannot leave it"). Every moment of a recording times every way out, in the open
 * post, in the list and on the post's own page. The file name puts it into the iPhone WebKit
 * project as well; both use the stand-in microphone of tests/recording-stubs.ts.
 */
type Place = "viewer" | "feed" | "page";
type Way = "x" | "post-x" | "history" | "page-back" | "escape" | "outside" | "tab" | "discard";
const WAYS: Record<Place, Way[]> = {
  viewer: ["x", "post-x", "history", "escape", "outside", "discard"],
  feed: ["x", "history", "escape", "outside", "tab", "discard"],
  page: ["x", "history", "page-back", "escape", "tab", "discard"],
};

const comments = (page: Page) => page.locator("section.comments");
const recorder = (page: Page) => page.locator(".composer-record-audio");
const field = (page: Page) => comments(page).getByRole("textbox", { name: "Add a comment" });
const done = (page: Page) => recorder(page).getByRole("button", { name: "Done", exact: true });
const tab = (page: Page, name: string) => page.getByRole("navigation").getByRole("link", { name, exact: true })
  .or(page.getByRole("navigation").getByRole("button", { name, exact: true })).filter({ visible: true }).first();

async function recording(page: Page) {
  await expect(recorder(page).getByRole("timer")).toBeVisible();
  await expect.poll(() => liveTracks(page)).toBe(1);
}
const MOMENTS: { name: string; plan?: MicPlan; reach?: (page: Page) => Promise<unknown>; over?: boolean }[] = [
  // The recorder comes with the page: with its file out of reach it still opens.
  { name: "recorder file out of reach", reach: recording },
  { name: "microphone being asked", plan: { mic: "asking" }, reach: (page) => expect.poll(() => page.evaluate(() => window.__mic.asked)).toBe(1) },
  { name: "microphone refused", plan: { mic: "refused" }, reach: (page) => expect(recorder(page).getByRole("alert")).toBeVisible() },
  { name: "no microphone", plan: { mic: "missing" }, reach: (page) => expect(recorder(page).getByRole("alert")).toBeVisible() },
  { name: "recorder can't start", plan: { recorder: "broken" }, reach: (page) => expect(recorder(page).getByRole("alert")).toBeVisible() },
  { name: "recording", reach: recording },
  { name: "paused", reach: async (page) => { await recording(page); await recorder(page).getByRole("button", { name: "Pause recording" }).click(); } },
  { name: "stopping hangs", plan: { recorder: "never-stops" }, reach: async (page) => { await recording(page); await done(page).click(); await expect(done(page)).toBeDisabled(); } },
  { name: "transcribing hangs", plan: { words: "waits" }, reach: async (page) => {
    await recording(page); await page.waitForTimeout(400); await done(page).click();
    await expect.poll(() => page.evaluate(() => window.__mic.finish.length), { timeout: 20_000 }).toBe(1);
  } },
  { name: "sound can't be read", plan: { recorder: "unreadable" }, reach: async (page) => {
    await recording(page); await page.waitForTimeout(400); await done(page).click(); await expect(recorder(page).getByRole("alert")).toBeVisible({ timeout: 20_000 });
  } },
  { name: "transcription failed", plan: { words: "fails" }, over: true, reach: async (page) => { await recording(page); await page.waitForTimeout(400); await done(page).click(); await expect(field(page)).toBeVisible({ timeout: 20_000 }); } },
  { name: "recording cancelled", over: true, reach: async (page) => { await recording(page); await recorder(page).getByRole("button", { name: "Cancel recording" }).click(); await expect(field(page)).toBeVisible(); } },
  { name: "comment sent", over: true, reach: async (page) => {
    await recording(page); await page.waitForTimeout(400); await done(page).click();
    await expect(field(page)).toHaveValue("A garden update.", { timeout: 20_000 });
    await comments(page).getByRole("button", { name: "Post comment" }).click();
    await expect(field(page)).toHaveValue("");
  } },
];

async function openComments(page: Page, place: Place) {
  await page.goto("/#people");
  await page.evaluate(() => { location.hash = "posts"; });
  const photo = page.getByRole("button", { name: "Open photo fullscreen" }).first();
  await expect(photo).toBeVisible();
  if (place === "viewer") {
    await photo.click();
    await page.getByRole("button", { name: "Show comments" }).click();
  } else if (place === "feed") {
    await page.locator('.post-feed [data-post-action="comments"]').first().click();
  } else {
    const id = await page.locator(".post-feed [data-post-id]").first().getAttribute("data-post-id");
    // As a tap inside the app does it: one more entry in the history.
    await page.evaluate((post) => {
      history.pushState({ appDepth: 1, backLabel: "Posts" }, "", `/?panel=post:${post}#posts`);
      dispatchEvent(new PopStateEvent("popstate"));
    }, id);
    await expect(page.locator("#context-pane article").first()).toBeVisible();
    if (!await comments(page).filter({ visible: true }).count()) await page.locator('#context-pane [data-post-action="comments"]').first().click();
  }
  await expect(field(page)).toBeVisible();
}

const quick = { timeout: 4000 };
async function leave(page: Page, place: Place, way: Way) {
  if (way === "x") await comments(page).getByRole("button", { name: "Close comments" }).click(quick);
  else if (way === "post-x") await page.getByRole("button", { name: "Close fullscreen media" }).click(quick);
  else if (way === "history") await page.goBack();
  else if (way === "page-back") await page.locator("#context-pane").getByRole("button", { name: /Back|Posts/ }).first().click(quick);
  else if (way === "escape") await page.keyboard.press("Escape");
  else if (way === "tab") {
    // The bar comes back when the page scrolls up.
    if (place === "feed") await page.evaluate(() => scrollTo(0, 0));
    await tab(page, "Events").click(quick);
  }
  else if (way === "discard") await recorder(page).getByRole("button", { name: /^(Cancel recording|Delete recording|Cancel)$/ }).click(quick);
  else if (place === "viewer") {
    const box = (await page.getByRole("group", { name: "Fullscreen media surface" }).boundingBox())!;
    await page.mouse.click(box.x + box.width / 3, box.y + 150);
  } else await page.locator(".post-feed article").first().locator(".post-text, p").first().click(quick);
}

/** Nothing of the recording is left, and the page is free: it scrolls and takes taps. */
async function expectFree(page: Page, place: Place, way: Way, over: boolean) {
  await expect(recorder(page), "recorder gone").toHaveCount(0, quick);
  await answerLate(page);
  await page.waitForTimeout(100);
  await expect.poll(() => liveTracks(page), { ...quick, message: "microphone off" }).toBe(0);
  // Discard, and a tap elsewhere in the list, give the field back; every other way closes the comments.
  const stays = way === "discard" || (way === "outside" && place === "feed") || (over && way === "escape" && place === "feed")
    // On a laptop the open post stays beside the other list (lib/panels.ts switchTab): only the recording ends.
    || (way === "tab" && place === "page" && page.viewportSize()!.width >= 900);
  if (stays) {
    await expect(field(page), "field back").toHaveValue("", quick);
    await field(page).fill("Typed", quick);
  } else await expect(comments(page), "comments closed").toHaveCount(0, quick);
  if (place === "viewer" && (way === "x" || way === "outside" || way === "discard")) {
    await page.getByRole("button", { name: "Close fullscreen media" }).click(quick);
  }
  // The post's own page is still open after these two.
  if (place === "page" && (way === "x" || way === "discard")) await page.goBack();
  await expect(page.locator("dialog[open]"), "no dialog left").toHaveCount(0, quick);
  // Repeated: after Back the browser first puts the list where it was.
  await expect.poll(() => page.evaluate(async () => {
    const root = document.documentElement;
    const locked = [root, document.body].some((node) => getComputedStyle(node).overflowY === "hidden") || !!document.querySelector(".app-shell[inert]");
    const from = root.scrollTop;
    scrollTo(0, from > 200 ? 0 : 400);
    await new Promise((resolve) => setTimeout(resolve, 100));
    return { locked, scrolls: root.scrollTop !== from || root.scrollHeight <= innerHeight, modal: root.dataset.modalOpen };
  }), { ...quick, message: "page scrolls" }).toEqual({ locked: false, scrolls: true, modal: undefined });
  if (way !== "tab") {
    // Closing the post brings the list back to it, which can hide the bar again: scroll up until it is there.
    await expect(async () => {
      await page.evaluate(() => scrollTo(0, 0));
      await tab(page, "Spaces").click({ timeout: 1000 });
    }).toPass({ timeout: 8000 });
    await expect(page, "taps work").toHaveURL(/#communities/, quick);
  }
}

test.beforeEach(async ({ page }) => { await stubMicrophone(page); });
const only = process.env.RECORDING_SIZE; // "390x664" for a run by hand at another size.
// The suite takes every moment in the open post and two in the other places; RECORDING_ALL=1 takes all.
const everywhere = !!process.env.RECORDING_ALL;
const usual = ["recording", "microphone refused"];

for (const place of ["viewer", "feed", "page"] as const) for (const moment of MOMENTS) {
  if (!everywhere && place !== "viewer" && !usual.includes(moment.name)) continue;
  test(`${place}, ${moment.name}: every way out works`, async ({ page }) => {
    test.setTimeout(240_000);
    if (only) { const [width, height] = only.split("x").map(Number); await page.setViewportSize({ width, height }); }
    const failed: string[] = [];
    for (const way of WAYS[place]) {
      if (moment.over && way === "discard") continue;
      await page.goto("about:blank");
      await openComments(page, place);
      await plan(page, moment.plan ?? {});
      if (moment.name.startsWith("recorder file")) await page.route(/PostAudioRecorder/, (route) => route.abort());
      await comments(page).getByRole("button", { name: "Record audio clip" }).click();
      try {
        await moment.reach?.(page).catch(async (error) => {
          throw new Error(`not reached: ${(await page.locator(".composer-record-audio, [role=status], [role=alert]").allInnerTexts()).join(" / ")} ${error}`);
        });
        await leave(page, place, way);
        await expectFree(page, place, way, !!moment.over);
        console.log(`OK | ${place} | ${moment.name} | ${way}`);
      } catch (error) {
        const line = String((error as Error).message).replace(/\u001b\[\d+m/g, "").split("\n").slice(0, 3).join(" ").slice(0, 260);
        console.log(`FAIL | ${place} | ${moment.name} | ${way} | ${line}`);
        failed.push(`${way}: ${line}`);
      }
      await page.unroute(/PostAudioRecorder/);
    }
    expect(failed).toEqual([]);
  });
}

test("play, pause and resume in the recorder keep the recording; a tap beside the comments ends it", async ({ page }) => {
  await openComments(page, "viewer");
  await comments(page).getByRole("button", { name: "Record audio clip" }).click();
  await recording(page);
  await page.waitForTimeout(600);
  await recorder(page).getByRole("button", { name: "Pause recording" }).click();
  await recorder(page).getByRole("button", { name: "Play recording" }).click();
  await recorder(page).getByRole("button", { name: /^(Play recording|Pause playback)$/ }).click();
  await recorder(page).getByRole("button", { name: "Resume recording" }).click();
  await expect(recorder(page).getByRole("button", { name: "Pause recording" })).toBeVisible();
  expect(await liveTracks(page)).toBe(1);
  await leave(page, "viewer", "outside");
  await expectFree(page, "viewer", "outside", false);
});

test("a chat voice message longer than a minute is sent and the microphone goes off", async ({ page, browserName }) => {
  test.skip(!everywhere, "Records for over a minute.");
  test.setTimeout(180_000);
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const voices = page.getByRole("log", { name: "Messages" }).locator(".cf-voice");
  await page.getByRole("log", { name: "Messages" }).waitFor();
  const before = await voices.count();
  await page.getByRole("button", { name: "Record a voice message" }).focus();
  await page.keyboard.press("Enter");
  await expect(page.getByRole("timer", { name: "Recording time" })).toContainText("1:05", { timeout: 90_000 });
  await page.locator(".composer .send").click();
  await expect(voices).toHaveCount(before + 1, { timeout: 30_000 });
  // The stand-in recorder of WebKit hands out one second.
  if (browserName === "chromium") await expect(voices.nth(before)).toContainText(/1:0\d/);
  await expect.poll(() => liveTracks(page)).toBe(0);
});
