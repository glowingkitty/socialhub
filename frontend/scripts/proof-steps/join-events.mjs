// Join an event, see it under "My upcoming events", then saved spaces pinned with their own pin.
export default async (page, { device }) => {
  const pause = (ms = 900) => page.waitForTimeout(ms);
  const shot = async (name) => page.screenshot({ path: `${process.env.SOCIALHUB_OUT ?? "test-results/discord-proof/join-events"}/${name}-${device}.png` });
  await pause(1500);
  await shot("1-events");
  const join = page.getByRole("button", { name: "Join", exact: true }).first();
  await join.click();
  await pause(1500);
  await shot("2-joined-my-upcoming");
  await page.locator(".gathering-slot > .gathering").first().click();
  await pause(1500);
  await shot("3-event-page");
  await page.goto(new URL("#spaces", page.url()).href);
  await pause(1500);
  await page.locator(".gathering-slot > .gathering").last().click();
  await pause();
  const save = page.getByRole("button", { name: "Save", exact: true });
  if (await save.isVisible().catch(() => false)) await save.click();
  await pause();
  await page.goto(new URL("#spaces", page.url()).href);
  await pause(2500);
  await shot("4-spaces-saved-pinned");
};
