import { expect, test } from "@playwright/test";

const source = { name: "Community Workshop", url: "https://example.org/workshop" };

test("guests can open community event and space details @phone", async ({ page }) => {
  await page.route("**/api/public/events", (route) => route.fulfill({ json: {
    events: [],
    community_events: [{
      id: "community-event", kind: "event", visibility: "public", body_access: "available",
      listing_source: source,
      item: {
        title: "Community Repair Night", text: "Bring something to repair.",
        starts_at: new Date(Date.now() + 86400_000).toISOString(),
        ends_at: new Date(Date.now() + 90000_000).toISOString(), timezone: "Europe/Berlin",
        external: { url: source.url },
        place: { label: "Community Workshop", address: "Berlin", lat_e6: 52520000, lon_e6: 13405000 },
      },
    }],
  } }));
  // Spaces are asked for nearest first with a limit and the reader's point (f2da4766).
  await page.route("**/api/public/spaces?*", (route) => route.fulfill({ json: {
    spaces: [{
      id: "community-space", title: "Community Workshop", category: "Makerspace", description: "A shared workshop.",
      address: "Berlin", city: "Berlin", latitude: 52.52, longitude: 13.405, saved: false, saves: 0,
      listing_source: source,
    }],
  } }));

  await page.goto("/#events");
  await page.getByRole("button", { name: "View Community Repair Night", exact: true }).click();
  const event = page.getByRole("region", { name: "Event details", exact: true });
  // An event has one action, its website, which falls back to the listing it came from.
  await expect(event.getByRole("link", { name: "Open website (Community Workshop)" })).toHaveAttribute("href", source.url);
  await event.getByRole("button", { name: "Back to Events", exact: true }).click();
  await expect(event).toHaveCount(0);

  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Spaces", exact: true }).click();
  await page.getByRole("button", { name: "View Community Workshop", exact: true }).click();
  const space = page.getByRole("region", { name: "Space details", exact: true });
  await space.getByRole("tab", { name: "About", exact: true }).click();
  // A space credits its listing with a plain link named after the source (94b701748).
  await expect(space.locator(".gathering-source").getByRole("link", { name: "Community Workshop", exact: true })).toHaveAttribute("href", source.url);
});

test("a visitor who opens Spaces directly sees them, also when they arrive after the app has started @phone", async ({ page }) => {
  await page.route("**/api/public/spaces?*", async (route) => {
    await new Promise((done) => setTimeout(done, 5000));
    await route.fulfill({ json: { spaces: [{
      id: "late-space", title: "Late Workshop", category: "Makerspace", description: "A shared workshop.",
      address: "Berlin", city: "Berlin", latitude: 52.52, longitude: 13.405, saved: false, saves: 0, listing_source: source,
    }] } });
  });
  await page.goto("/#spaces");
  await expect(page.getByRole("button", { name: "View Late Workshop", exact: true })).toBeVisible({ timeout: 20000 });
});
