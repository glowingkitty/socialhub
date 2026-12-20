// A conference's parent page, programme and search (docs/specs/conference-schedules.md).
// Live: --base https://socialhub.glowingkitty.com/ with CONFERENCE_SEARCH=<a word from a session title>.
// The parent's id is a pure function of the conference id (CONFERENCE_ID, default 40c3); the browser demo uses the id itself.
import { createHash } from "node:crypto";

const uuidV5 = (name) => {
  const bytes = createHash("sha1").update(`socialhub:${name}`).digest().subarray(0, 16);
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = bytes.toString("hex");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
};

export default async (page, { checkpoint }) => {
  const pause = (ms = 900) => page.waitForTimeout(ms);
  const conference = process.env.CONFERENCE_ID ?? "40c3";
  const parent = process.env.CONFERENCE_DEMO ? conference : uuidV5(`conference:${conference}`);
  const word = process.env.CONFERENCE_SEARCH ?? "Opening";
  await pause(1500);
  await page.goto(new URL(`/?panel=event:${parent}#events`, page.url()).toString());
  await pause(2500);
  await checkpoint("congress-page");
  const schedule = page.getByRole("region", { name: "Schedule" });
  await schedule.evaluate((e) => e.scrollIntoView({ block: "start" }));
  await pause(1500);
  await checkpoint("congress-schedule");
  await page.goto(new URL("/#events", page.url()).toString());
  await pause(1500);
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  await page.getByRole("textbox", { name: "Search events" }).fill(word);
  await pause(2500);
  await page.getByRole("button", { name: "Show results" }).click();
  await pause(2000);
  await checkpoint("congress-search");
};
