import { expect } from "@playwright/test";

export default async function spaceComposer(page, { caption, checkpoint }) {
  const hold = async (state) => {
    await checkpoint(state);
    await page.waitForTimeout(1400);
  };
  const dialog = page.getByRole("dialog", { name: "Add space" });
  const location = dialog.getByRole("searchbox", { name: "Location", exact: true });
  await expect(location).toHaveValue("");
  caption("The Space form starts with a blank location.");
  await hold("empty-location");
  await location.fill("Community Workshop");
  await location.press("Enter");
  await dialog.getByRole("button", { name: "Community Workshop, 10 Canal Road, Berlin" }).click();
  await expect(location).toHaveValue("Community Workshop, 10 Canal Road, Berlin");
  caption("Choose a search result to fill in the location.");
  await hold("location-chosen");
  const suggested = dialog.getByRole("list", { name: "Suggested interests" });
  await suggested.scrollIntoViewIfNeeded();
  await expect(suggested.getByRole("button")).toHaveCount(6);
  caption("Six suggestions appear below the interest search.");
  await hold("suggested-interests");
  await dialog.getByRole("button", { name: "Show all", exact: true }).click();
  await expect(dialog.getByRole("group", { name: "Interest categories" })).toBeVisible();
  caption("Show all opens the interest categories.");
  await hold("browse-interests");
  await dialog.getByRole("searchbox", { name: "Search interests" }).fill("bouldering");
  await dialog.getByRole("button", { name: /Climbing/ }).click();
  await expect(dialog.getByRole("button", { name: "Remove Climbing" })).toBeVisible();
  caption("Search and select an interest.");
  await hold("selected-interest");
}
