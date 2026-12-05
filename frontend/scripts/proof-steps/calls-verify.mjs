// Proof: the security code is hidden by default and shows under ••• → Verify encryption
// (Marco, 30 Nov 2026; docs/specs/calls.md). Demo mode.
const pause = (page, ms) => page.waitForTimeout(ms);
const screen = (page) => page.getByRole("dialog", { name: "Call with Lena" });

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  await page.getByRole("button", { name: "Call Lena" }).click({ button: "right" });
  await screen(page).getByRole("status").filter({ hasText: /^0:0\d$/ }).waitFor({ timeout: 10_000 });
  caption("A call no longer shows the security code by default");
  await pause(page, 2000);
  await checkpoint?.("default");
  await screen(page).getByRole("button", { name: "Call options" }).click();
  caption("••• has Verify encryption");
  await pause(page, 1400);
  await checkpoint?.("menu");
  await screen(page).getByRole("menuitem", { name: "Verify encryption" }).click();
  caption("The four emoji with one line on what comparing them means");
  await pause(page, 2400);
  await checkpoint?.("verify");
  await screen(page).getByRole("button", { name: "Done" }).click();
  caption("Done hides it again");
  await pause(page, 1400);
  await screen(page).getByRole("button", { name: "End call" }).click();
  await pause(page, 1200);
}
