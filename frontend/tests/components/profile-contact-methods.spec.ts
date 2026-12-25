import { expect, test } from "@playwright/test";
import { emptyDraft, type ContactDraft } from "../../src/lib/demo";
import { withMessenger } from "../../src/lib/private-messengers";
import { showAllWays } from "../person";

test("the contact methods preview exposes Signal for copying and Telegram for opening", async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(navigator.clipboard, "writeText", {
      value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
    });
  });
  await page.goto("/dev/preview/PrivateMessengers?chrome=0");
  const methods = page.getByRole("region", { name: "Ways to reach Robin" });
  await showAllWays(page, methods);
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

test("the Signal field accepts a Signal share link and rejects a different provider", () => {
  const draft = emptyDraft();
  expect(withMessenger(draft, "signal", "https://t.me/robin_example")).toHaveProperty("error");
  const signal = "https://signal.me/#eu/opaque-example";
  const next = withMessenger(draft, "signal", signal);
  expect("error" in next).toBe(false);
  expect((next as ContactDraft).accounts[0]).toMatchObject({ platform: "signal", href: signal });
});
