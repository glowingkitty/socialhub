import { expect } from "@playwright/test";

export default async function (page, { checkpoint, caption }) {
  const base = page.url();
  await page.goto(new URL("/profile?view=public", base).href);
  await page.getByRole("button", { name: "Signup", exact: true }).click();
  const signup = page.getByRole("dialog", { name: "Create a demo profile" });
  await signup.getByLabel("Name", { exact: true }).fill("Robin Example");
  await signup.getByLabel("Email", { exact: true }).fill("robin@example.test");
  await signup.getByRole("button", { name: "Create demo profile", exact: true }).click();
  await page.getByRole("dialog", { name: "What are you into?" }).getByRole("button", { name: "Skip for now" }).click();
  const onboarding = page.getByRole("dialog", { name: "Add your people" });
  await expect(onboarding).toBeVisible();
  caption("Onboarding ends with an optional contact import.");
  await page.waitForTimeout(900);
  await checkpoint("onboarding");
  await onboarding.getByRole("button", { name: "Skip for now" }).click();
  await page.goto(new URL("/#people", base).href);
  await page.locator(".add-fab").click();
  await page.getByRole("menuitem", { name: "Import contacts", exact: true }).click();
  await expect(page.locator(".contact-import").getByRole("heading", { name: "Add your people" })).toBeVisible();
  caption("Open Import contacts from the People plus button.");
  await expect(page.getByRole("button", { name: "Telegram", exact: true })).toBeVisible();
  await page.waitForTimeout(1050);
  await checkpoint("sources");

  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Import from Signal" })).toBeVisible();
  caption("Choose Signal and open a synthetic export.");
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  await expect(page.getByRole("heading", { name: "Review contacts" })).toBeVisible();
  await checkpoint("review");
  await page.waitForTimeout(1000);
  await page.getByRole("checkbox", { name: /Juniper Vale/ }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");
  caption("Save one contact from the review list.");
  await page.waitForTimeout(1000);

  await page.getByRole("button", { name: "Change source" }).click();
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  const match = page.getByRole("checkbox", { name: /Juniper Vale.*Existing contact/ });
  await expect(match).toBeVisible();
  caption("Telegram suggests adding its link to the same contact.");
  await checkpoint("match");
  await page.waitForTimeout(900);
  await match.check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByText("0 new contacts · Added Telegram to 1 existing contact.")).toBeVisible();
  caption("The existing record gets the selected link.");
  await page.waitForTimeout(900);
}
