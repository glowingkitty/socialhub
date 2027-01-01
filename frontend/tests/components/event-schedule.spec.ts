import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

test.use({ locale: "en-US" });

test("the Congress schedule switches days and searches sessions across the programme", async ({ page }) => {
  await preview(page, "EventSchedule");
  const schedule = page.getByRole("region", { name: "Schedule" });
  await expect(schedule.getByRole("button", { name: "Sun, Dec 27", exact: true })).toHaveAttribute("aria-pressed", "true");
  await schedule.getByRole("button", { name: "Tue, Dec 29", exact: true }).click();
  // Only what is near the screen is drawn: scroll until the session is there.
  const meetup = schedule.getByRole("button", { name: /Onesie Makers Meetup/ });
  await expect(async () => {
    await page.evaluate(() => scrollBy(0, innerHeight * 0.8));
    expect(await meetup.count()).toBe(1);
  }).toPass({ intervals: [50] });
  await expect(meetup).toContainText("16:00–17:00");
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

test("the schedule groups sessions by room, strikes cancelled ones through and flags tickets", async ({ page }) => {
  await preview(page, "EventSchedule", "states");
  const schedule = page.getByRole("region", { name: "Schedule" });
  // Rooms in order, the unknown room last.
  const rooms = await schedule.getByRole("heading", { level: 3 }).allTextContents();
  expect(rooms).toEqual([...rooms].sort((a, b) => (a === "Room to be announced" ? 1 : 0) - (b === "Room to be announced" ? 1 : 0) || a.localeCompare(b)));
  expect(rooms).toContain("Hall A");
  expect(rooms.at(-1)).toBe("Room to be announced");
  const cancelled = schedule.getByRole("listitem").filter({ hasText: "Cancelled sample talk" });
  await expect(cancelled.getByText("Cancelled", { exact: true })).toBeVisible();
  await expect(cancelled.locator("strong")).toHaveCSS("text-decoration-line", "line-through");
  await expect(cancelled.getByText("Ticket required", { exact: true })).toBeVisible();
  const hallB = schedule.getByRole("listitem").filter({ hasText: "Sample talk in Hall B" });
  await expect(hallB.getByText("Ticket required")).toHaveCount(0);
  await expect(schedule.getByRole("link", { name: "Schedule data: Chaos Computer Club" })).toHaveAttribute("href", /^https:\/\//);
});

test("the schedule tells people to mark the conference before starring sessions", async ({ page }) => {
  await preview(page, "EventSchedule", "locked");
  await expect(page.getByRole("note")).toHaveText("Mark 40C3 as Going or Interested first to star sessions");
  await preview(page, "EventSchedule");
  await expect(page.getByRole("note")).toHaveCount(0);
});

test("the schedule finds a talk by its words, whatever the hyphens, case, accents and order", async ({ page }) => {
  await preview(page, "EventSchedule", "big");
  const schedule = page.getByRole("region", { name: "Schedule" });
  const field = schedule.getByRole("searchbox", { name: "Find a session" });
  const talk = schedule.getByRole("button", { name: /End-to-End Encryption is not the End of the Story/ });
  for (const words of ["end to end encryption", "ENCRYPTION  end-to-end", "story café zoe"]) {
    await field.fill(words);
    await expect(talk).toBeVisible();
    await expect(schedule.getByRole("listitem")).toHaveCount(1);
  }
  await field.fill("end to end knitting");
  await expect(schedule.getByText("No sessions found.")).toBeVisible();
});
