// Proof (live staging, signed out): People lists the real public profiles before the dummies,
// and a public profile asks guests to sign up to send message requests.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  caption("People, signed out: real public profiles first, nearest city first");
  const cards = page.locator(".people-grid .profile-card");
  await cards.first().waitFor();
  await pause(page, 1500);
  await checkpoint?.("directory");
  caption("Scrolling loads more; the dummy profiles come only after every real one");
  for (let i = 0; i < 30 && !(await page.locator(".people-grid .profile-card .dummy-label").count()); i++) {
    await page.mouse.wheel(0, 1600);
    await pause(page, 400);
  }
  await page.locator(".people-grid .profile-card .dummy-label").first().scrollIntoViewIfNeeded();
  await page.mouse.wheel(0, -300);
  await pause(page, 1200);
  await checkpoint?.("dummies-after");
  caption("A public profile: picture, name and city; guests are asked to sign up to message");
  await page.evaluate(() => window.scrollTo({ top: 0 }));
  await cards.filter({ hasNot: page.locator(".dummy-label") }).first().click();
  await page.getByTestId("guest-profile").waitFor();
  await pause(page, 1500);
  await checkpoint?.("public-profile");
}
