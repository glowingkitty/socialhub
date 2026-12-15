import { expect, test } from "@playwright/test";

test("a shared event location returns to regular event cards and clear restores the list", async ({ page }) => {
  await page.route("https://tile.openstreetmap.org/**", route => route.abort());
  await page.goto("/#events");
  await page.evaluate(async () => {
    const storePath = "/src/lib/demo.ts";
    const previewPath = "/src/lib/components/CommunityMap.preview.ts";
    const { demo, saveDemo } = await import(storePath);
    const { stackedEvents } = await import(previewPath);
    demo.events = [...stackedEvents, ...demo.events.filter((item: { id: string }) => item.id === "zine-fair")];
    saveDemo();
  });
  await page.getByRole("button", { name: "Show map", exact: true }).click();
  await page.getByRole("button", { name: "2 events", exact: true }).click();
  const list = page.locator(".section-body[data-section=events]");
  const clear = list.getByRole("button", { name: "Remove location filter: Workshop" });
  await expect(clear).toBeVisible();
  await expect(page.locator(".section-map-wrap[data-section=events]")).not.toHaveClass(/\bexpanded\b/);
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(list.locator(".gathering")).toHaveCount(2);
  await expect(list.locator(".gathering").first()).toContainText("Morning repair");
  await expect(list.locator(".gathering").last()).toContainText("Evening repair");
  await list.getByRole("button", { name: "View Morning repair", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Morning repair", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Back to Events", exact: true }).click();
  await clear.click();
  await expect(clear).toHaveCount(0);
  await expect(list.getByRole("button", { name: "View Small Zine Fair", exact: true })).toBeVisible();
});

test("shared Space pins filter the regular Spaces list", async ({ page }) => {
  await page.route("https://tile.openstreetmap.org/**", route => route.abort());
  await page.goto("/#spaces");
  await page.evaluate(async () => {
    const storePath = "/src/lib/demo.ts";
    const { demo, saveDemo } = await import(storePath);
    const original = demo.spaces.find((space: { id: string }) => space.id === "xhain");
    demo.spaces = [
      { ...original, id: "makers", title: "Makers studio" },
      { ...original, id: "repair", title: "Repair studio" },
      ...demo.spaces.filter((space: { id: string }) => space.id !== "xhain"),
    ];
    saveDemo();
  });
  await page.getByRole("button", { name: "Show map", exact: true }).click();
  await page.getByRole("button", { name: "2 spaces", exact: true }).click();
  const list = page.locator(".section-body[data-section=spaces]");
  const clear = list.getByRole("button", { name: /^Remove location filter:/ });
  await expect(clear).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(list.locator(".gathering")).toHaveCount(2);
  await expect(list).toContainText("Makers studio");
  await expect(list).toContainText("Repair studio");
  await clear.click();
  await expect(list.locator(".gathering").nth(2)).toBeVisible();
});

test("shared People pins filter the regular People cards", async ({ page }) => {
  await page.route("https://tile.openstreetmap.org/**", route => route.abort());
  await page.goto("/#events");
  await page.evaluate(async () => {
    const storePath = "/src/lib/demo.ts";
    const { demo, saveDemo } = await import(storePath);
    const contact = (id: string, name: string, meetingPlace: object) => ({
      id, name, meetingPlace, email: "", phone: "", notes: "",
    });
    const studio = { name: "Repair Studio", city: "Berlin", latitude: 52.5132, longitude: 13.4537, source: "search" };
    demo.people = [];
    demo.contacts = [
      contact("local-ada", "Ada", studio),
      contact("local-robin", "Robin", studio),
      contact("far-lee", "Lee", { name: "Hamburg Workshop", city: "Hamburg", latitude: 53.55, longitude: 9.99, source: "search" }),
    ];
    localStorage.setItem("socialhub.peopleMapLayers", JSON.stringify({ home: false, met: true, current: false }));
    saveDemo();
  });
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "People", exact: true }).click();
  await page.getByRole("button", { name: "Show map", exact: true }).click();
  await page.getByRole("button", { name: "2 people here. View people", exact: true }).click();
  const list = page.locator(".section-body[data-section=people]");
  const clear = list.getByRole("button", { name: "Remove location filter: Repair Studio" });
  await expect(clear).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(list.locator("[data-person-id]")).toHaveCount(2);
  await expect(list).toContainText("Ada");
  await expect(list).toContainText("Robin");
  await clear.click();
  await expect(list.locator('[data-person-id="contact:far-lee"]')).toBeVisible();
});
