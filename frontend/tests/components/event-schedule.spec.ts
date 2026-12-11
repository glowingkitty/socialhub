import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

test.use({ locale: "en-US" });

test("the Congress schedule switches days and searches sessions across the programme", async ({ page }) => {
  await preview(page, "EventSchedule");
  const schedule = page.getByRole("region", { name: "Schedule" });
  await expect(schedule.getByRole("button", { name: "Sun, Dec 27", exact: true })).toHaveAttribute("aria-pressed", "true");
  await schedule.getByRole("button", { name: "Tue, Dec 29", exact: true }).click();
  await expect(schedule.getByRole("button", { name: /Onesie Makers Meetup/ })).toContainText("16:00–17:00");
  await schedule.getByRole("searchbox", { name: "Find a session" }).fill("mental health meetup");
  const session = schedule.getByRole("button", { name: /AI and Mental Health Meetup/ });
  await expect(session).toContainText("17:30–18:30");
  await expect(session).toContainText("Room to be announced");
  await page.evaluate(() => {
    window.addEventListener("schedule-preview-select", (event) => {
      document.body.dataset.session = (event as CustomEvent<string>).detail;
    });
  });
  await session.click();
  await expect(page.locator("body")).toHaveAttribute("data-session", /^40c3-/);
  await schedule.getByRole("searchbox", { name: "Find a session" }).fill("gentrification meetup");
  await expect(schedule.getByText("No sessions found.")).toBeVisible();
});
