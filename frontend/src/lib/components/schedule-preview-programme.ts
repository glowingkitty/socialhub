import type { ConferenceSummary, EventItem } from "#lib/types";

/**
 * An invented programme as big as a real congress (1,013 sessions on four days), for previews and
 * tests: short and long titles, one very long word, long web addresses as room or speaker.
 */
const words = "Repair Radio Garden Maps Open Hardware Kitchen Privacy Satellites Archive Synthesizer Welding Libraries Protocol Bicycle Weather Printing Microscopes Language Lighthouse".split(" ");
const longest = "Rindfleischetikettierungsüberwachungsaufgabenübertragungsgesetz"; // i18n-ignore: invented programme
const perDay = [262, 338, 291, 121];
const rooms = ["Hall One", "Hall Zero", "Workshop A", "Workshop B", "Tea Room", "Assembly of the very long-winded friends of handmade synthesizers", // i18n-ignore: invented programme
  "https://example.org/assemblies/where-everybody-meets/second-floor/left-of-the-lighthouse-behind-the-kitchen", ...Array.from({ length: 33 }, (_, index) => `Assembly ${index + 1}`)]; // i18n-ignore: invented programme

export const bigConference: ConferenceSummary = {
  id: "sample-congress", name: "Sample Congress", shortName: "Sample Congress", parentEventId: "sample-congress", ticketRequired: true,
  timezone: "Europe/Berlin", startsOn: "2026-12-27", endsOn: "2026-12-30", sessionCount: 1013,
  source: { name: "Example", url: "https://example.org/schedule", attribution: "Schedule data: Example" },
};

const pick = (index: number, salt: number) => words[(index * 7 + salt * 5 + (index >> 3)) % words.length];
const invented: EventItem[] = perDay.flatMap((count, day) => Array.from({ length: count }, (_, index): EventItem => {
  const start = new Date(Date.UTC(2026, 11, 27 + day, 9, Math.floor(index * 780 / count / 5) * 5));
  const end = new Date(start.getTime() + [30, 40, 60, 90][index % 4] * 60_000);
  const title = [pick(index, day), "and", pick(index, day + 1), ...(index % 3 ? [] : ["for everyone who always wanted to know how", pick(index, day + 2), "and", pick(index, day + 3), "really work together"]),
    ...(index % 25 === 4 ? [longest] : []), `#${index + 1}`].join(" ");
  return {
    id: `sample-${day}-${index}`, parentEventId: "sample-congress", title, description: "", category: "Session", startsAt: start.toISOString(), endsAt: end.toISOString(),
    date: "", time: "", venue: "", address: "", spaceId: "", image: "", attendees: [], going: false, x: 0, y: 0, ticketRequired: true, conference: bigConference,
    ...(index % 9 === 8 ? {} : { room: rooms[(index * 11 + day) % rooms.length] }),
    ...(index % 2 ? { host: index % 21 ? `${pick(index, 9)} Collective` : "https://example.org/people/a-speaker-with-a-really-long-profile-address-and-no-name" } : {}),
  };
}));
/** Plus one talk whose title and speaker have hyphens and accents, for the search. */
export const bigProgramme: EventItem[] = [...invented, {
  ...invented[40], id: "sample-hyphens", title: "End-to-End Encryption is not the End of the Story", host: "Zoë from the Café", room: "Hall One", // i18n-ignore: invented programme
}];
