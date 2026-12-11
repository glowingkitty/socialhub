// Import public schedule facts from the official Congress Hub's aggregated calendar.
// Pass a saved .ics file as the first argument to reproduce a snapshot offline.
import { readFile, writeFile } from "node:fs/promises";
import { parseIcs, unescapeText } from "./ical.mjs";

const feed = "https://api.events.ccc.de/congress/2026/ical/events/";
const hub = "https://events.ccc.de/congress/2026/hub/en/";
const meetups = new Set([
  "ai-and-mental-health-meetup-overload-job-worries-a",
  "onesie-makers-meetup-sew-your-own-cosy-outfit",
  "social-media-without-enshittification-meetup",
]);
const input = process.argv[2];
const raw = input ? await readFile(input, "utf8") : await fetch(feed).then((response) => {
  if (!response.ok) throw new Error(`40C3 calendar: HTTP ${response.status}`);
  return response.text();
});
const date = (value) => {
  const match = /^(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)(\d\d)Z$/.exec(value);
  return match && `${match[1]}-${match[2]}-${match[3]}T${match[4]}:${match[5]}:${match[6]}Z`;
};
const sessions = new Map();
for (const event of parseIcs(raw).events) {
  const field = (name) => unescapeText(event[name]?.[0]?.value ?? "").trim();
  if (field("STATUS") === "CANCELLED") continue;
  const id = field("UID");
  const title = field("SUMMARY");
  const startsAt = date(field("DTSTART"));
  const endsAt = date(field("DTEND"));
  const url = field("URL");
  if (!id || !title || !startsAt || !endsAt || endsAt <= startsAt || !url.startsWith(`${hub}event/`)) {
    throw new Error(`Invalid calendar entry: ${id} ${title}`);
  }
  if (sessions.has(id)) throw new Error(`Duplicate calendar entry: ${id}`);
  const room = field("LOCATION");
  const slug = new URL(url).pathname.split("/").filter(Boolean).at(-1);
  sessions.set(id, {
    id, title, startsAt, endsAt, url,
    ...(!room || /^(tbd|tba)$/i.test(room) ? {} : { room }),
    ...(meetups.has(slug) ? { organizer: "Glowing Kitty" } : {}),
  });
}
if (!sessions.size) throw new Error("The Congress calendar returned no sessions");
const snapshot = {
  source: feed,
  scheduleUrl: `${hub}schedule/`,
  sessions: [...sessions.values()].sort((a, b) => a.startsAt.localeCompare(b.startsAt) || a.title.localeCompare(b.title)),
  drafts: [{ id: "gentrification-meetup", title: "Gentrification meetup", organizer: "Glowing Kitty" }],
};
await writeFile(new URL("../../catalog/congress-40c3.json", import.meta.url), JSON.stringify(snapshot, null, 2) + "\n");
console.log(`40C3: ${sessions.size} sessions, ${snapshot.drafts.length} unscheduled draft`);
