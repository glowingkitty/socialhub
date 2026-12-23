// Proof steps for Settings → Security (docs/specs/account-security.md), fixture demo: the device
// list, signing out a device, "Confirm it's you" before a new password, the recovery key shown
// once, and the app lock with a PIN.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.locator("[data-person-id]").first().waitFor();
  await pause(page, 500);
  await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.waitFor();
  await menu.getByRole("button", { name: "Security", exact: true }).click();
  caption("Settings → Security: signed-in devices, password, recovery key, alerts, app lock");
  await pause(page, 1600);
  await checkpoint?.("security");

  await menu.getByTestId("security-devices-row").click();
  const devices = page.getByRole("dialog", { name: "Signed-in devices" });
  await devices.getByRole("button", { name: "Sign out iPhone" }).click();
  const confirm = page.getByRole("dialog", { name: "Sign out iPhone?" });
  await confirm.waitFor();
  caption("Signing out a device asks first and says what it does");
  await pause(page, 1500);
  await checkpoint?.("sign-out-confirm");
  await confirm.getByRole("button", { name: "Sign out" }).click();
  await pause(page, 1000);
  await page.keyboard.press("Escape");
  await pause(page, 400);

  await menu.getByRole("button", { name: "Change password" }).click();
  const password = page.getByRole("dialog", { name: "Change password" });
  await password.getByLabel("New password", { exact: true }).fill("a much longer password 2026");
  await password.getByLabel("Repeat new password").fill("a much longer password 2026");
  await password.getByRole("button", { name: "Change password" }).click();
  const reauth = page.getByRole("dialog", { name: "Confirm it’s you" });
  await reauth.waitFor();
  await reauth.getByRole("button", { name: /Send a code to/ }).click();
  await reauth.getByLabel("Code from the email").fill("123456");
  caption("A new password, passkey or recovery key needs “Confirm it’s you” first");
  await pause(page, 1500);
  await checkpoint?.("reauth");
  await reauth.getByRole("button", { name: "Confirm" }).click();
  await pause(page, 1200);

  await menu.getByTestId("security-recovery").click();
  await page.getByRole("dialog", { name: "Recovery key", exact: true }).getByRole("button", { name: "Create a recovery key" }).click();
  const key = page.getByRole("dialog", { name: "Your new recovery key" });
  await key.waitFor();
  caption("The new recovery key is shown once");
  await pause(page, 1500);
  await checkpoint?.("recovery-key");
  await key.getByRole("button", { name: "Done" }).click();
  await pause(page, 500);
  await page.keyboard.press("Escape");
  await pause(page, 400);

  await menu.getByRole("switch", { name: "Lock SocialHub" }).scrollIntoViewIfNeeded();
  await menu.getByRole("switch", { name: "Lock SocialHub" }).check();
  const form = page.getByRole("form", { name: "Choose a PIN" });
  await form.getByLabel("PIN", { exact: true }).fill("246810");
  await form.getByLabel("Repeat PIN").fill("246810");
  caption("App lock is off by default; on the web it uses a PIN and says what it can't do");
  await pause(page, 1500);
  await checkpoint?.("app-lock");
  await form.getByRole("button", { name: "Turn on" }).click();
  await pause(page, 600);
  await page.reload();
  const lock = page.getByRole("dialog", { name: "SocialHub is locked" });
  await lock.waitFor();
  caption("Locked: SocialHub opens again with the PIN");
  await pause(page, 1200);
  await checkpoint?.("locked");
  await lock.getByLabel("PIN").fill("246810");
  await lock.getByRole("button", { name: "Unlock" }).click();
  await pause(page, 1000);
}
