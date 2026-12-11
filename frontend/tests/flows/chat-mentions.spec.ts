import { expect, test } from "@playwright/test";
// @ts-expect-error The proof steps are plain JavaScript shared with proof-capture.mjs.
import steps from "../../scripts/proof-steps/chat-mentions.mjs";

test("@ mentions a space and an event: picker, filtering, cards, opening and not available", async ({ page }) => {
  await page.goto("/chats");
  await steps(page);
});

test("the picker works by keyboard and Escape closes it without sending", async ({ page }) => {
  await page.goto("/chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const composer = page.getByRole("textbox", { name: "Message", exact: true });
  const picker = page.getByRole("listbox", { name: "Mention a community, event or project" });
  await composer.click();
  await composer.pressSequentially("@");
  await expect(picker).toBeVisible();
  await page.keyboard.press("ArrowDown");
  await expect(picker.getByRole("option").nth(1)).toHaveAttribute("aria-selected", "true");
  await page.keyboard.press("Escape");
  await expect(picker).toBeHidden();
  await expect(composer).toHaveValue("@");
  // An email address is not a mention.
  await composer.fill("");
  await composer.pressSequentially("mail me at a@b");
  await expect(picker).toBeHidden();
  await composer.fill("");
  await composer.pressSequentially("@zzzqqq");
  await expect(picker.getByText("No communities, events or projects match “zzzqqq”")).toBeVisible();
  // Removing the "@Name" from the draft drops the mention.
  await composer.fill("");
  await composer.pressSequentially("@Neighbourhood G");
  await page.keyboard.press("Enter");
  await expect(composer).toHaveValue("@Neighbourhood Garden ");
  await expect(page.getByLabel("Mentioned").getByText("Neighbourhood Garden")).toBeVisible();
  await composer.fill("never mind");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const last = page.getByRole("log", { name: "Messages" }).locator(".message-row.own").last();
  await expect(last).toContainText("never mind");
  await expect(last.locator(".mention-card")).toHaveCount(0);
});
