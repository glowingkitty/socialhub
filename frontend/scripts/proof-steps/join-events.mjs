// Join an event, see it under "My upcoming events", then saved spaces pinned with their own pin.
export default async (page, { checkpoint }) => {
  const pause = (ms = 900) => page.waitForTimeout(ms);
  await pause(1500);
  await checkpoint("events");
  const join = page.getByRole("button", { name: "Join", exact: true }).first();
  await join.click();
  await pause(1500);
  await checkpoint("joined");
  await page.locator(".gathering-slot > .gathering").first().click();
  await pause(1500);
  await checkpoint("event-page");
  await page.goto(new URL("#spaces", page.url()).href);
  await page.reload();
  await pause(1500);
  const space = page.getByRole("button", { name: "View xHain Hack & Makespace", exact: true });
  await space.evaluate((element) => element.scrollIntoView({ block: "center" }));
  await pause();
  await space.click();
  await pause();
  const save = page.getByRole("button", { name: "Save", exact: true });
  if (await save.isVisible().catch(() => false)) await save.click();
  await pause();
  await page.goto(new URL("#spaces", page.url()).href);
  await page.reload();
  await pause(2500);
  await checkpoint("spaces");
};
