// Removal requests (DSA Art. 16; owner decision 6 Dec 2026, fix 7; docs/specs/removal-requests.md):
// the public page /removal-request works without an account; fill it in, the good-faith statement
// enables Send, and the receipt shows a reference. Then the same form in Settings. Synthetic data.
import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  await page.goto(new URL("/removal-request", page.url()).href);
  await expect(page.getByRole("heading", { name: "Request removal of content", level: 1 })).toBeVisible();
  caption("A public page: no account needed");
  await page.waitForTimeout(1400);
  await checkpoint?.("public-form");

  const about = page.getByRole("textbox", { name: /What is it about\?/ });
  await about.click();
  await about.pressSequentially("https://socialhub.example/p/abc123", { delay: 25 });
  await page.getByRole("radio", { name: "Intimate image shared without consent" }).check();
  await page.getByRole("textbox", { name: /Explain why/ }).fill("It is a private photo of me, shared without my consent.");
  await page.getByRole("textbox", { name: /Your email/ }).fill("someone@example.org");
  caption("What, why and an email address for the answer");
  await page.waitForTimeout(1000);
  await checkpoint?.("filled");
  await page.getByRole("checkbox", { name: /in good faith/ }).check();
  await page.getByRole("button", { name: "Send request" }).click();
  await expect(page.getByRole("heading", { name: "We received your request" })).toBeVisible();
  caption("Received: a person reviews it and answers by email");
  await page.waitForTimeout(1600);
  await checkpoint?.("received");

  await page.goto(new URL("/#people", page.url()).href);
  const menu = page.getByRole("dialog", { name: "Settings" });
  const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible');
  await expect(async () => {
    if (!(await menu.isVisible())) await opener.first().click();
    await expect(menu).toBeVisible({ timeout: 2_000 });
  }).toPass({ timeout: 15_000 });
  await menu.getByRole("button", { name: "Request removal of content", exact: true }).click();
  await expect(menu.getByRole("button", { name: "Send request" })).toBeVisible();
  caption("The same form in Settings, further down");
  await page.waitForTimeout(1500);
  await checkpoint?.("settings");
}
