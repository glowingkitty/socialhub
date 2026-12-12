import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  await page.locator(".header-right .my-profile").click();
  const profile = page.getByRole("dialog", { name: "Your profile" });
  const login = profile.getByRole("button", { name: "Log in", exact: true });
  await expect(profile.getByRole("button", { name: "Continue" })).toHaveClass(/primary/);
  await expect(login).toBeVisible();
  expect(await profile.evaluate((dialog) => getComputedStyle(dialog, "::backdrop").backdropFilter)).toContain("blur(");
  caption("The profile button opens the name and consent sheet. Log in is below Continue.");
  await checkpoint("guest-profile-choice");
  const name = profile.getByRole("textbox", { name: "Your name" });
  await name.fill("Mika");

  await login.click();
  const account = page.getByRole("dialog", { name: "SocialHub account" });
  await expect(account.getByRole("tab", { name: "Log in" })).toHaveAttribute("aria-selected", "true");
  await expect(account.getByRole("button", { name: "Log in with a passkey" })).toBeVisible();
  await expect(account.getByLabel("Password", { exact: true })).toBeVisible();
  caption("Log in opens the existing passkey or email and password form.");
  await checkpoint("guest-profile-login");
  await page.waitForTimeout(1200);

  await account.getByRole("button", { name: "Back", exact: true }).click();
  await expect(account).toHaveCount(0);
  await expect(name).toHaveValue("Mika");
  caption("Back returns to the profile sheet with the typed name still there.");
  await checkpoint("back-to-profile");
  await page.waitForTimeout(1000);
}
