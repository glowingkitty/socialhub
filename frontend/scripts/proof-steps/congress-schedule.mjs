export default async function steps(page, { caption, checkpoint }) {
  const congress = page.getByRole("button", { name: /View 40C3: Chaos Communication Congress/ }).filter({ visible: true }).first();
  await congress.click();
  const schedule = page.getByRole("region", { name: "Schedule" });
  await schedule.getByRole("heading", { name: "Schedule" }).scrollIntoViewIfNeeded();
  caption("The Congress event opens its own schedule, with sessions grouped by day.");
  await checkpoint("conference");
  await schedule.getByRole("button", { name: "Tue 29 Dec", exact: true }).click();
  await schedule.getByRole("searchbox", { name: "Find a session" }).pressSequentially("onesie", { delay: 140 });
  const session = schedule.getByRole("button", { name: /Onesie Makers Meetup/ });
  await session.waitFor();
  caption("Search across all days. The Hub lists the time and has yet to confirm a room.");
  await checkpoint("session-search");
  await session.click();
  await page.getByRole("heading", { name: /Onesie Makers Meetup/ }).waitFor();
  caption("The selected meetup opens as a child event with its own detail page.");
}
