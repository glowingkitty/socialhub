// Proof steps for Interests (used by proof-capture.mjs, start at --hash people): a profile you've
// met with a shared interest highlighted, About me's interests editor with synonym search, an own tag that is
// refused and one that is added, then the Interests filter with its count badge in People and
// Events.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.goto(new URL("/people?person=lena", page.url()).href);
  const pane = page.locator(".context-pane");
  await pane.getByRole("tab", { name: "About me", exact: true }).click();
  caption("Lena's interests: Climbing is private to people she's met, and one of yours");
  await pause(page, 1600);
  await checkpoint?.("shared-highlight");

  await page.goto(new URL("/profile", page.url()).href);
  await page.getByRole("tab", { name: "About me", exact: true }).click();
  await page.getByRole("button", { name: "Edit interests", exact: true }).click();
  const dialog = page.getByRole("region", { name: "Interests", exact: true });
  const search = dialog.getByRole("searchbox", { name: "Search interests" });
  await search.scrollIntoViewIfNeeded();
  await search.pressSequentially("trekking", { delay: 60 });
  caption("Search with synonyms: “trekking” finds Hiking");
  await pause(page, 1200);
  await checkpoint?.("synonym-search");
  await dialog.getByRole("button", { name: /^Hiking matches “trekking”/ }).click();
  await search.fill("");
  await search.pressSequentially("beating up people", { delay: 40 });
  await dialog.getByRole("button", { name: "Add “beating up people” as your own tag" }).click();
  caption("Own tags are checked first: this one is refused with a friendly reason");
  await pause(page, 1600);
  await checkpoint?.("tag-refused");
  await search.fill("");
  await search.pressSequentially("Night swimming", { delay: 50 });
  await dialog.getByRole("button", { name: "Add “Night swimming” as your own tag" }).click();
  caption("Allowed: added as your own tag, private until you make it public");
  await pause(page, 1400);
  await checkpoint?.("tag-added");
  await dialog.getByRole("button", { name: "Save interests", exact: true }).click();
  caption("Your profile: public first, private ones with a lock");
  await pause(page, 1500);
  await checkpoint?.("own-chips");

  await page.goto(new URL("/#people", page.url()).href);
  const trigger = page.getByRole("button", { name: "Search and filter", exact: true });
  await trigger.click();
  let panel = page.getByRole("dialog", { name: "Filter people", exact: true });
  const group = panel.getByRole("group", { name: "Interests" });
  await group.scrollIntoViewIfNeeded();
  await group.getByRole("checkbox", { name: /^Climbing/ }).check();
  caption("People: an Interests group in the existing filter (dots mark yours)");
  await pause(page, 1400);
  await checkpoint?.("people-filter");
  await panel.getByRole("button", { name: "Show results", exact: true }).click();
  caption("The filter button shows how many filters are on");
  await pause(page, 1500);
  await checkpoint?.("people-filtered");

  await page.goto(new URL("/#events", page.url()).href);
  await trigger.click();
  panel = page.getByRole("dialog", { name: "Filter events", exact: true });
  await panel.getByRole("group", { name: "Interests" }).getByRole("checkbox", { name: /^Repair/ }).check();
  await panel.getByRole("button", { name: "Show results", exact: true }).click();
  caption("Events and spaces carry interest tags too");
  await pause(page, 1500);
  await checkpoint?.("events-filtered");

  await page.getByRole("button", { name: "Add event", exact: true }).first().click();
  const form = page.getByRole("form", { name: "Create event" });
  const tags = form.getByRole("group", { name: "Interests (optional)" });
  const find = tags.getByRole("searchbox", { name: "Search interests" });
  await find.scrollIntoViewIfNeeded();
  await find.pressSequentially("bouldering", { delay: 60 });
  await tags.getByRole("button", { name: /^Climbing matches “bouldering”/ }).click();
  caption("The event composer takes up to five curated interest tags");
  await pause(page, 1600);
  await checkpoint?.("event-composer-interests");
}
