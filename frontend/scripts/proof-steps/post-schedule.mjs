import { expect } from "@playwright/test";

export default async function recordSchedule(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: "Create post", exact: true }).click();
  const composer = page.getByRole("form", { name: "Create a post" });
  await composer.getByRole("textbox", { name: "Your post" }).fill("The community garden opens tomorrow morning.");
  await composer.getByRole("button", { name: "Post", exact: true }).hover();
  await page.mouse.down();
  const picker = page.getByRole("dialog", { name: "Schedule post" });
  await expect(picker.getByLabel("Date and time")).toBeVisible();
  await page.mouse.up();
  caption("Holding Post opens the schedule picker.");
  await checkpoint("date");
  await page.waitForTimeout(1700);
  await picker.getByRole("button", { name: "Schedule", exact: true }).click();
  const list = page.getByRole("dialog", { name: "Scheduled posts" });
  await expect(list.getByText("The community garden opens tomorrow morning.")).toBeVisible();
  caption("The composer shows the scheduled post and its publication time.");
  await checkpoint("list");
  await page.waitForTimeout(1700);
  await list.getByRole("button", { name: "Edit schedule" }).click();
  const editor = page.getByRole("dialog", { name: "Edit schedule" });
  await editor.getByLabel("Post text").fill("The community garden opens tomorrow at eleven.");
  const newTime = new Date(Date.now() + 2 * 60 * 60_000);
  const local = new Date(newTime.getTime() - newTime.getTimezoneOffset() * 60_000);
  await editor.getByLabel("Date and time").fill(local.toISOString().slice(0, 16));
  await editor.getByRole("button", { name: "Save", exact: true }).click();
  await expect(list.getByText("The community garden opens tomorrow at eleven.")).toBeVisible();
  caption("The post and its publication time can both be changed.");
  await checkpoint("edited");
  await page.waitForTimeout(1700);
}
