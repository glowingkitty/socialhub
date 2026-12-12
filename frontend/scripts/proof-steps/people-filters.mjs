export default async function steps(page, { checkpoint }) {
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  const panel = page.getByRole("dialog", { name: "Filter people", exact: true });
  await panel.getByRole("combobox", { name: "Sort" }).waitFor();
  await checkpoint("filter-sheet");
  await panel.getByRole("button", { name: "Add your languages first to filter by languages" }).click();
  const setup = page.getByRole("dialog", { name: "Languages", exact: true });
  const input = setup.getByRole("textbox", { name: "Languages (separate with commas)" });
  await input.fill("English");
  await setup.getByRole("button", { name: "Private", exact: true }).click();
  await setup.getByRole("button", { name: "Copy from public" }).click();
  await input.fill("English, German");
  await checkpoint("set-yourself-first");
  await setup.getByRole("button", { name: "Save", exact: true }).click();
  await panel.getByRole("combobox", { name: "Languages", exact: true }).selectOption("English");
  await panel.getByRole("button", { name: "Show results" }).click();
  await page.locator('[data-person-id="lena"]').waitFor();
  await checkpoint("filtered-results");
}
