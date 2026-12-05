// Proof steps for the community catalog (used by proof-capture.mjs against the live build):
// Events lists the upcoming community events, Spaces the open-directory spaces with their source
// and data credit, and a search without results says so while the map stays silent.
const pause = (page, ms) => page.waitForTimeout(ms);

async function open(page, section) {
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: section, exact: true }).click();
  await page.locator(".gathering").first().waitFor({ timeout: 30_000 });
  await pause(page, 900);
}

export default async function steps(page, { caption, checkpoint }) {
  await open(page, "Events");
  caption("Events: upcoming community events from the spaces' own calendars");
  await pause(page, 1600);
  await checkpoint?.("events");
  await page.getByRole("button", { name: /^View / }).filter({ visible: true }).first().click();
  caption("A community listing: no creator, a link to its source");
  await pause(page, 1800);
  await checkpoint?.("event-detail");
  await open(page, "Spaces");
  caption("Spaces: hackerspaces, makerspaces, fab labs and queer centres nearby");
  await pause(page, 1600);
  await checkpoint?.("spaces");
  await page.getByRole("button", { name: /^View / }).filter({ visible: true }).first().click();
  caption("Each space names its sources and their licences");
  await pause(page, 1800);
  await checkpoint?.("space-detail");
  await open(page, "Events");
  await page.getByRole("button", { name: "Search and filter", exact: true }).filter({ visible: true }).first().click();
  const filter = page.getByRole("dialog", { name: "Filter events" });
  await filter.getByRole("textbox", { name: "Search events" }).pressSequentially("zzqx", { delay: 90 });
  await filter.getByRole("button", { name: "Show results" }).click();
  caption("A search without results: the list says so, the map shows no message");
  await pause(page, 2200);
  await checkpoint?.("no-results");
}
