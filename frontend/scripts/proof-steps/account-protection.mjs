import { expect } from "@playwright/test";

export default async function (page, { caption, checkpoint }) {
  const card = page.getByRole("heading", { name: "Protect your account so you never lose your chats" });
  await expect(card).toBeVisible();
  await checkpoint("card");
  caption("Open the account protection card.");
  await page.getByRole("button", { name: "Protect my account" }).click();
  const dialog = page.getByRole("dialog", { name: "Protect your account" });
  await expect(dialog.getByRole("button", { name: /Add a passkey/ })).toBeVisible();
  await expect(dialog.getByRole("button", { name: /Create a recovery key/ })).toBeVisible();
  caption("SocialHub offers a passkey first, with a recovery key as the other option.");
  await checkpoint("choices");
  await dialog.getByRole("button", { name: /Create a recovery key/ }).click();
  const reauth = page.getByRole("dialog", { name: "Confirm it’s you" });
  await reauth.getByRole("button", { name: /Send a code to/ }).click();
  await reauth.getByLabel("Code from the email").fill("123456");
  await reauth.getByRole("button", { name: "Confirm", exact: true }).click();
  const key = page.getByLabel("Recovery key", { exact: true });
  await expect(key).toBeVisible();
  const save = page.getByRole("button", { name: "Done", exact: true });
  await expect(save).toBeDisabled();
  caption("Confirm your identity, then save the recovery key before leaving this screen.");
  await checkpoint("save-key");
  const text = await key.textContent();
  await page.getByLabel("Type the last 4 characters of the key").fill(text.slice(-4));
  await expect(save).toBeEnabled();
  caption("Enter the last four characters to confirm that the key is saved.");
  await save.click();
  await expect(card).toBeVisible();
}
