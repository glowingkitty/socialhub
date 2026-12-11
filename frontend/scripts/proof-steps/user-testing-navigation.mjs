import { expect } from "@playwright/test";

async function settled(page) {
  await page.waitForFunction(() => document.getAnimations().every((animation) =>
    animation.playState !== "running" || animation.effect?.getTiming().iterations === Infinity));
}

export default async function steps(page, { caption, checkpoint }) {
  const view = page.locator(".app-shell > .view-fab");
  await view.click();
  const map = page.getByRole("region", { name: "Map of people" });
  await expect(map).toBeVisible();
  await settled(page);
  await map.getByRole("button", { name: "Zoom out" }).click();
  await expect(map.locator(".leaflet-container").or(map.locator(".leaflet-map-pane")).first()).toBeVisible();
  await settled(page);
  caption("The People map opens and responds to zoom.");
  await checkpoint("people-map");
  await view.click();

  await page.getByRole("button", { name: "View Marco's profile", exact: true }).first().click();
  const pane = page.locator("#context-pane");
  await pane.getByRole("button", { name: "Message", exact: true }).click();
  const chat = pane.getByRole("region", { name: "Conversation with Marco", exact: true });
  await expect(chat).toBeVisible();
  if (page.viewportSize().width >= 900) {
    await page.getByRole("navigation", { name: "Main navigation", exact: true }).getByRole("link", { name: "Posts" }).click();
    await expect(page.locator("#main-content").getByRole("form", { name: "Create a post" })).toBeVisible();
    await expect(chat).toBeVisible();
    await settled(page);
    caption("Posts opens alongside the same conversation.");
    await checkpoint("chat-pane-across-tabs");
  }
}
