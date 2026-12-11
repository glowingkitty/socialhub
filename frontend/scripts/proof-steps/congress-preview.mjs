export default async function steps(page, { caption, checkpoint }) {
  const schedule = page.getByRole("region", { name: "Schedule" });
  await schedule.waitFor();
  if (await page.getByRole("navigation", { name: "Main navigation" }).count()) {
    throw new Error("Component proof must use the bare preview");
  }
  caption("The bare schedule opens on the first day of Congress.");
  await checkpoint("first-day");
  await schedule.getByRole("button", { name: "Tue 29 Dec", exact: true }).click();
  await schedule.getByRole("searchbox", { name: "Find a session" }).pressSequentially("onesie", { delay: 140 });
  const session = schedule.getByRole("button", { name: /Onesie Makers Meetup/ });
  await session.waitFor();
  caption("Search across all days to find the onesie meetup.");
  await session.evaluate((element) => {
    window.addEventListener("schedule-preview-select", () => { element.dataset.opened = "true"; }, { once: true });
  });
  await session.click();
  await schedule.locator("[data-opened=true]").waitFor();
}
