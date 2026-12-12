// People default order and "Shown around …" (docs/specs/people-location.md).
export default async function steps(page, { checkpoint }) {
  const line = page.getByTestId("people-location-line");
  await line.waitFor();
  await checkpoint("shown-around-line");
  const inTown = page.locator('[data-group="in-town"]');
  await inTown.scrollIntoViewIfNeeded();
  await page.waitForTimeout(600);
  await checkpoint("in-town-now-first");
  await line.scrollIntoViewIfNeeded();
  await line.click();
  await page.getByTestId("people-location-panel").waitFor();
  await page.waitForTimeout(800);
  await checkpoint("location-panel");
  const search = page.getByTestId("people-location-search");
  await search.fill("Hamburg");
  await search.press("Enter");
  await page.getByText("Shown around Hamburg").waitFor();
  await page.waitForTimeout(600);
  await checkpoint("shown-around-hamburg");
  await page.getByTestId("people-location-done").click();
  await inTown.scrollIntoViewIfNeeded();
  await page.waitForTimeout(600);
  await checkpoint("in-town-hamburg");
  await line.scrollIntoViewIfNeeded();
  await line.click();
  await page.getByTestId("people-location-home").click();
  await page.getByText("Shown around Berlin").first().waitFor();
  await checkpoint("back-home");
}
