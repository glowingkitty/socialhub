import { expect, test } from "@playwright/test";

// Owner, build 14: scheduling a post says so, and afterwards when it goes out
// ("Scheduled for today at 19:30"; Apple ScheduledPostCopyTests and ScheduleUITests).
test("a scheduled post says when it goes out", async ({ page }) => {
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  const tools = composer.getByRole("group", { name: "Post attachments and audience" });
  await composer.getByRole("textbox", { name: "Your post" }).fill("The garden opens tomorrow morning.");
  await tools.locator(".composer-action-toggle").click();
  await tools.getByRole("button", { name: "Scheduled posts" }).click();
  const sheet = composer.getByRole("dialog", { name: "Scheduled posts" });
  await sheet.getByRole("button", { name: "Schedule post" }).click();
  // The same sheet, now titled for the new post.
  const form = composer.getByRole("dialog");
  // Tomorrow at 09:30, local time.
  const when = new Date();
  when.setDate(when.getDate() + 1);
  when.setHours(9, 30, 0, 0);
  const pad = (n: number) => String(n).padStart(2, "0");
  await form.getByLabel("Date and time").fill(`${when.getFullYear()}-${pad(when.getMonth() + 1)}-${pad(when.getDate())}T09:30`);
  await form.getByRole("button", { name: "Schedule", exact: true }).click();
  await expect(page.getByText(/^Scheduled for tomorrow at 09:30/)).toBeVisible();
});
