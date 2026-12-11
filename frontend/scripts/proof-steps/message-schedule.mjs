import { expect } from "@playwright/test";

export default async function recordSchedule(page, { caption, checkpoint }) {
  await page.locator(".chat-item").first().click();
  const draft = page.getByRole("textbox", { name: "Message", exact: true });
  const send = page.getByRole("button", { name: "Send", exact: true });
  await draft.fill("I’ll meet you at the station at ten.");
  await send.hover();
  await page.mouse.down();
  const dialog = page.getByRole("dialog", { name: "Schedule message" });
  await expect(dialog.getByLabel("Date and time")).toBeVisible();
  await page.mouse.up();
  caption("Holding Send opens the schedule picker.");
  await checkpoint("date");
  await dialog.getByRole("button", { name: "Schedule", exact: true }).click();
  const list = page.getByRole("dialog", { name: "Scheduled messages" });
  await expect(list.getByText("I’ll meet you at the station at ten.")).toBeVisible();
  await expect(draft).toHaveValue("");
  caption("The scheduled message appears in the chat’s schedule list.");
  await checkpoint("list");
  await list.getByRole("button", { name: "Edit schedule" }).click();
  await page.getByRole("dialog", { name: "Edit schedule" }).getByLabel("Message", { exact: true }).fill("I’ll meet you at the station at eleven.");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(list.getByText("I’ll meet you at the station at eleven.")).toBeVisible();
  caption("The scheduled text can be edited before delivery.");
  await checkpoint("edited");
  await list.getByRole("button", { name: "Cancel schedule" }).click();
  await list.getByRole("button", { name: "Confirm cancellation" }).click();
  await expect(list.getByText("No scheduled messages.")).toBeVisible();
  caption("Cancelling removes the item from the schedule list.");
}
