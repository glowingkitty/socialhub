import { expect } from "@playwright/test";

// Rough last seen (docs/specs/last-seen.md): the chat header, the profile, the Privacy switch.
export default async function (page, { caption, checkpoint }) {
  // The demo asks once about notifications when a chat opens (off in tests): "Not now".
  await page.addLocatorHandler(page.getByRole("heading", { name: /^Get notified when/ }), async () => {
    await page.getByRole("button", { name: "Not now" }).first().click();
  });
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  const header = page.locator(".chat-header").last();
  await expect(header.getByTestId("chat-last-seen")).toHaveText("Active today");
  caption("Someone you met in person: a rough “Active today” under their name, never a time.");
  await checkpoint("chat-header");
  await page.waitForTimeout(1800);

  await header.locator(".partner img").click();
  await expect(page.getByTestId("profile-last-seen").last()).toHaveText("Active today");
  caption("Their profile says the same.");
  await checkpoint("profile");
  await page.waitForTimeout(1800);

  await page.goto(new URL("/#chats", page.url()).href);
  await page.getByRole("button", { name: /^Open conversation with Friday Makers, group/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  await expect(page.locator(".chat-header").last().getByTestId("chat-last-seen")).toHaveCount(0);
  caption("Never in groups.");
  await page.waitForTimeout(1500);

  const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first();
  for (let i = 0; i < 4 && (await opener.count()) === 0; i++) {
    await page.keyboard.press("Escape");
    await page.waitForTimeout(250);
  }
  await opener.click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.getByRole("button", { name: "Privacy and security", exact: true }).click();
  const toggle = menu.getByTestId("last-seen-setting");
  await toggle.scrollIntoViewIfNeeded();
  await expect(toggle).toBeChecked();
  caption("Privacy: “Show when I was last active”, on by default.");
  await checkpoint("privacy-on");
  await page.waitForTimeout(1800);
  await toggle.uncheck();
  await expect(menu.getByRole("status").filter({ hasText: "Saved." })).toBeVisible();
  caption("Turned off: effective at once, and you don’t see anyone else’s either.");
  await checkpoint("privacy-off");
  await page.waitForTimeout(1500);
  for (let i = 0; i < 4 && (await menu.isVisible()); i++) {
    await page.keyboard.press("Escape");
    await page.waitForTimeout(200);
  }
  await page.goto(new URL("/#chats", page.url()).href);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  await expect(page.locator(".chat-header").last().getByTestId("chat-last-seen")).toHaveCount(0);
  caption("Christopher’s chat now shows no last seen.");
  await checkpoint("chat-off");
  await page.waitForTimeout(1800);
}
