import { expect, test } from "@playwright/test";
import { PASSWORD, acceptProfileSheet, account, enrollAuthenticator, logIn, mailCode, opened, dismissPlanWelcomeWhenShown, fillPrivateName, signUp, skipPublicPhoto, skipRemainingSignupSteps } from "./backend";

test("signup checks the chosen username globally and suggests free ones @phone", async ({ page, browser }) => {
  test.setTimeout(180_000);
  const taken = account("taken");
  const first = await browser.newPage();
  try {
    await signUp(first, taken);
  } finally {
    await first.close();
  }
  // A guest (name only) who then picks a username that is already an account name.
  await page.goto("/#people");
  await opened(page);
  // The start page shows someone new "Log in"; the profile button is on the other sections.
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Posts" }).click();
  await page.getByRole("button", { name: "Your profile", exact: true }).click();
  await acceptProfileSheet(page, taken.username);
  await page.goto("/#people");
  await page.getByRole("button", { name: /^Sign up(?: to sync)?$/ }).first().click();
  const form = page.getByRole("form", { name: "Sign up" });
  const me = account("upgrade");
  await form.getByLabel("Email").fill(me.email);
  const after = Date.now();
  await form.getByRole("button", { name: "Send code" }).click();
  await form.getByLabel("Code from the email").fill(await mailCode(me.email, after));
  const username = form.getByRole("textbox", { name: "Username" });
  // Guests have no username to carry over: the public one is chosen here.
  await expect(username).toHaveValue("");
  await username.fill(taken.username);
  await expect(form.getByText(`${taken.username} is already taken.`)).toBeVisible({ timeout: 15000 });
  const suggestions = form.getByRole("group", { name: "Available usernames" }).getByRole("button");
  await expect(suggestions.first()).toBeVisible();
  const suggestion = (await suggestions.first().textContent())!;
  await suggestions.first().click();
  await expect(username).toHaveValue(suggestion);
  await expect(form.getByText(`${suggestion} is available.`)).toBeVisible({ timeout: 15000 });
  await form.getByLabel("Password", { exact: true }).fill(PASSWORD);
  await form.getByLabel('Confirm password', { exact: true }).fill(PASSWORD);
  await form.getByRole("button", { name: "Create account" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-signed-in", suggestion, { timeout: 30000 });
  // The name from the guest phase is kept in step 2, after the optional public photo.
  await dismissPlanWelcomeWhenShown(page);
  await skipPublicPhoto(page);
  await expect(page.getByRole("dialog", { name: "Add a photo of your face" }).getByRole("textbox", { name: "Private name" })).toHaveValue(taken.username);
  await fillPrivateName(page, suggestion);
  await skipRemainingSignupSteps(page);
  // The same identity carries on; an authenticator login on a fresh browser reaches it.
  const secret = await enrollAuthenticator(page);
  const fresh = await browser.newPage();
  try {
    await logIn(fresh, { ...me, username: suggestion }, secret);
  } finally {
    await fresh.close();
  }
});
