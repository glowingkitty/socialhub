export default async function steps(page, { caption, checkpoint }) {
  await caption("A one-to-one chat starts with the person, how you met and the chat settings.");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await log.getByTestId("chat-start").waitFor();
  const later = page.getByRole("button", { name: "Not now" });
  if (await later.isVisible().catch(() => false)) await later.click();
  await log.evaluate(list => list.scrollTo({ top: 0, behavior: "smooth" }));
  await page.waitForTimeout(2500);
  await checkpoint("start");
  await log.getByTestId("disappearing-top").click();
  await caption("Tapping the settings opens the chat settings.");
  await page.waitForTimeout(2000);
}
