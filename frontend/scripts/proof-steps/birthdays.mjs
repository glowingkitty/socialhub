// Proof steps for Birthdays: About me group (day/month, year opt-in, visibility).
const pause = (page, ms) => page.waitForTimeout(ms);
export default async function steps(page, { caption, checkpoint }) {
  await page.goto("/profile");
  await page.getByRole("tab", { name: "About me", exact: true }).click();
  const group = page.getByRole("region", { name: "Birthday" });
  await group.waitFor();
  caption("Birthday in About me: visible to close friends by default");
  await pause(page, 1200);
  await group.getByLabel("Birthday month").selectOption("2");
  await group.getByLabel("Birthday day").selectOption("29");
  await pause(page, 600);
  await group.getByLabel("Show my age / year").check();
  await group.getByLabel("Birthday year").fill("1996");
  await group.getByLabel("Birthday year").blur();
  caption("29 Feb, with the year as a separate opt-in");
  await group.scrollIntoViewIfNeeded();
  await pause(page, 1200);
  await group.getByLabel("Who can see it").selectOption("met");
  caption("Choose who can see it: nobody, close friends or people I've met");
  await pause(page, 1600);
  await checkpoint?.("own-birthday");
}
