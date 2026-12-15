import { expect } from "@playwright/test";

import showLocationList from "./discovery-location-filter.mjs";

export default async function (page, { checkpoint, caption }) {
  await page.goto(new URL("/#events", page.url()).href);
  await showLocationList(page, { checkpoint, caption });
  await page.goto(new URL("/dev/preview/CommunityCreateSheet?chrome=0&variant=long", page.url()).href);
  const form = page.getByRole("dialog", { name: "New community" });
  await form.getByRole("textbox", { name: "Community name" }).fill("Neighbourhood repair");
  await form.getByRole("searchbox").fill("Repair Studio 30");
  const option = form.getByRole("button", { name: "Repair Studio 30" });
  await option.click();
  await expect(option).toHaveAttribute("aria-pressed", "true");
  caption("Search finds a Space beyond the initial suggestions and keeps it selected.");
  await checkpoint("community-search");
  await form.getByRole("button", { name: "Close", exact: true }).click();
  await expect(form).toBeHidden();
  caption("Close dismisses the community form while it has a draft.");
}
