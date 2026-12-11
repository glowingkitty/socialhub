import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const section = page.getByRole("region", { name: "Close friends & people you met" });
  const heading = section.getByRole("heading");
  await expect(heading).toBeVisible();
  await heading.evaluate((node) => {
    node.scrollIntoView({ block: "start" });
    let container = node.parentElement;
    while (container && container.scrollHeight <= container.clientHeight) container = container.parentElement;
    container?.scrollBy(0, -110);
  });
  await expect(heading).toBeInViewport();
  const ids = await section.locator("[data-person-id]").evaluateAll((cards) => cards.map((card) => card.dataset.personId));
  expect(ids.slice(0, 5).sort()).toEqual(["ava", "lena", "marco", "mira", "ravi"]);
  caption("Close friends appear first in one section with the people you met.");
  await checkpoint("grid");
  await page.getByRole("button", { name: "Show map" }).click();
  const legend = page.getByRole("group", { name: "Map pins" });
  const current = legend.getByRole("button", { name: "Current city" });
  await expect(legend.getByRole("button", { name: "Home", exact: true })).toHaveAttribute("aria-pressed", "true");
  await expect(legend.getByRole("button", { name: "Where we met" })).toHaveAttribute("aria-pressed", "true");
  await expect(page.locator('[data-badge="current"]').first()).toBeVisible();
  caption("The map shows home addresses, shared current cities, and meeting places.");
  await current.click();
  await expect(current).toHaveAttribute("aria-pressed", "false");
  await expect(page.locator('[data-badge="current"]')).toHaveCount(0);
  caption("Turn off current-city pins with their own map switch.");
  await current.click();
  await expect(page.locator('[data-badge="current"]').first()).toBeVisible();
  caption("Turn current-city pins back on.");
}
