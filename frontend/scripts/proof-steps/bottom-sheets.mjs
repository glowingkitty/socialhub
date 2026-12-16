// Events filter and search, then the post composer's audience and location sheets.
export default async (page, { device }) => {
  const out = process.cwd().endsWith("frontend") ? "test-results" : "frontend/test-results";
  const shot = (name) => page.screenshot({ path: `${out}/discord-proof/sheets/${name}-${device}.png` });
  const pause = () => page.waitForTimeout(900);
  const close = async () => { await page.keyboard.press("Escape"); await pause(); };
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  await pause();
  await page.getByRole("textbox", { name: "Search events" }).pressSequentially("craft", { delay: 120 });
  await pause();
  await shot("events-filter");
  await page.getByRole("button", { name: "Close filters" }).click();
  await pause();
  await page.goto(new URL("#posts", page.url()).href);
  await pause();
  const composer = page.locator("[data-post-composer]");
  await composer.getByRole("textbox").first().click();
  await composer.getByRole("button", { name: /^Audience/ }).click();
  await pause();
  await shot("audience");
  await close();
  await composer.getByRole("button", { name: /location/i }).first().click();
  await pause();
  await shot("location");
};
