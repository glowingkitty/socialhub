import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  await page.evaluate(() => {
    Object.defineProperty(navigator.clipboard, "writeText", {
      value: async (value) => { document.documentElement.dataset.lastCopied = value; },
    });
  });
  await page.getByRole("button", { name: "View Lena's profile" }).click();
  const profile = page.getByRole("region", { name: "Profile details" });
  await profile.getByRole("tab", { name: "About me" }).click();
  const methods = profile.getByRole("region", { name: "Ways to reach Lena" });
  await expect(methods.getByRole("heading")).toBeVisible();
  await methods.scrollIntoViewIfNeeded();
  caption("Contact methods are at the top of About me.");
  await checkpoint("about");
  await page.waitForTimeout(1400);
  const signal = methods.getByRole("button", { name: /^Copy Signal username/ });
  const username = (await signal.getAttribute("aria-label")).replace("Copy Signal username ", "");
  caption("Tap Signal to copy the username.");
  await signal.click();
  await expect(page.locator("html")).toHaveAttribute("data-last-copied", username);
  await page.waitForTimeout(1400);
  caption("Message opens a conversation inside SocialHub.");
  await profile.getByRole("button", { name: "Message", exact: true }).click();
  await expect(page.getByRole("log", { name: "Messages" })).toBeVisible();
  await checkpoint("chat");
}
