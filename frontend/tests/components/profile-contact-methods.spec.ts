import { expect, test } from "@playwright/test";

test("the contact methods preview exposes Signal for copying and Telegram for opening", async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(navigator.clipboard, "writeText", {
      value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
    });
  });
  await page.goto("/dev/preview/PrivateMessengers?chrome=0");
  const methods = page.getByRole("region", { name: "Ways to reach Robin" });
  await expect(methods.getByRole("heading")).toHaveText("Ways to reach Robin");
  await expect(methods.getByText("robin.42", { exact: true })).toHaveCount(0);
  for (const [platform, label] of [["email", "Email"], ["signal", "Signal"], ["bluesky", "Bluesky"], ["mastodon", "Mastodon"]]) {
    const item = methods.locator("li").filter({ hasText: label });
    await expect(item.locator("small")).toHaveText(label);
    await expect(item.locator(`[data-platform="${platform}"] svg path`)).toHaveCount(1);
  }
  await expect(methods.getByRole("link", { name: "Open Telegram @robin_example" })).toHaveAttribute("href", "https://t.me/robin_example");
  await methods.getByRole("button", { name: "Copy Signal username robin.42" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-last-copied", "robin.42");
  await expect(methods.locator("[data-private]")).toHaveCount(0);
});

test("the Signal field accepts a Signal share link and rejects a different provider", async ({ page }) => {
  await page.goto("/dev/preview/PrivateMessengers?chrome=0");
  const methods = page.getByRole("region", { name: "Ways to reach Robin" });
  await methods.getByRole("button", { name: "Add a way to reach Robin" }).click();
  await methods.getByRole("textbox", { name: "Signal" }).fill("https://t.me/robin_example");
  await methods.getByRole("button", { name: "Save" }).click();
  await expect(methods.getByRole("alert")).toBeVisible();
  const signal = "https://signal.me/#eu/opaque-example";
  await methods.getByRole("textbox", { name: "Signal" }).fill(signal);
  await methods.getByRole("button", { name: "Save" }).click();
  await expect(methods.getByRole("link", { name: /^Open Signal/ })).toHaveAttribute("href", signal);
});
