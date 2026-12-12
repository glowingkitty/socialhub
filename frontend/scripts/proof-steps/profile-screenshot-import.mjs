import { expect } from "@playwright/test";
import { syntheticProfile } from "./profile-screenshot-fixture.ts";

export default async function (page, { checkpoint, caption }) {
  // Seed the existing contact with the same name through the actual Signal import.
  const source = page.locator(".contact-import");
  await page.locator(".add-fab").click();
  await page.getByRole("menuitem", { name: "Import contacts", exact: true }).click();
  await source.getByRole("button", { name: "Signal", exact: true }).click();
  await source.getByRole("button", { name: "Try with a sample file" }).click();
  await source.getByRole("checkbox", { name: /Juniper Vale/ }).check();
  await source.getByRole("button", { name: "Import selected (1)" }).click();
  await source.getByRole("button", { name: "Change source" }).click();
  const payload = await syntheticProfile(page.context());
  await source.getByRole("button", { name: "Profile screenshot" }).click();
  caption("Choose Profile screenshot and open a synthetic Instagram profile.");
  await source.locator('input[type="file"]').setInputFiles({ name: "profile.png", mimeType: "image/png", buffer: payload });
  await expect(source.getByRole("textbox", { name: "Username" })).toHaveValue("juniper.vale", { timeout: 25000 });
  await expect(source.getByRole("textbox", { name: "Name", exact: true })).toHaveValue("Juniper Vale");
  caption("Local text recognition fills the name and username. SocialHub suggests the existing contact.");
  await source.getByRole("radio", { name: "Juniper Vale" }).check();
  await checkpoint("review");
  await page.waitForTimeout(1000);
  await source.getByText("Profile photo", { exact: true }).click();
  const preview = source.getByRole("button", { name: "Select photo crop" });
  const box = await preview.boundingBox();
  await preview.click({ position: { x: box.width * .17, y: box.height * .14 } });
  await expect(source.getByRole("checkbox", { name: "Keep the cropped photo" })).toBeChecked();
  caption("Position the square crop over the avatar.");
  await checkpoint("crop");
  await page.waitForTimeout(1000);
  await source.getByRole("button", { name: "Update contact" }).click();
  await expect(source.getByRole("status")).toHaveText("Contact updated.");
  const stored = await page.evaluate(() => JSON.parse(localStorage.getItem("socialhub-ui-demo-v1")).contacts);
  expect(stored).toHaveLength(1);
  expect(stored[0].photoId).toBeTruthy();
  expect(stored[0].accounts).toEqual(expect.arrayContaining([expect.objectContaining({ handle: "juniper.vale" })]));
  caption("Add the Instagram link and cropped avatar to the existing contact.");
  await page.waitForTimeout(900);
}
