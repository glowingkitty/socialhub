import { expect } from "@playwright/test";

// The one-screen project form, a place taken from "@", the date card and the Projects section.
export default async function (page, { caption, checkpoint }) {
  await page.getByRole("tab", { name: "Projects", exact: true }).click();
  await page.getByRole("button", { name: "Create project", exact: true }).click();
  const form = page.getByRole("form", { name: "Create project" });
  await expect(form).toBeVisible();
  caption("One screen: the name and description first, everything else is an icon.");
  await checkpoint("empty");
  await page.waitForTimeout(1500);
  await form.getByLabel("Project name").fill("Remote controlled ball pit");
  const text = form.getByLabel("Description");
  await text.click();
  await text.pressSequentially("A fun team project at @xHa", { delay: 60 });
  const option = page.getByRole("option").first();
  await expect(option).toBeVisible();
  caption("The same @ list as posts and chats.");
  await page.waitForTimeout(1200);
  await option.click();
  await expect(form.getByTestId("project-place")).toBeVisible();
  caption("The space named with @ becomes the place, as a card with an X.");
  await checkpoint("place-from-mention");
  await page.waitForTimeout(1800);
  await form.getByRole("button", { name: "Date", exact: true }).click();
  await expect(form.getByText("Starts", { exact: true })).toBeVisible();
  caption("The calendar adds a start date; a time only if you add one.");
  await checkpoint("date");
  await page.waitForTimeout(1600);
  await form.getByRole("button", { name: /^Audience:/ }).click();
  const audience = page.getByRole("dialog", { name: "Choose audience" });
  caption("Who can see it: the post composer's three choices.");
  await page.waitForTimeout(1400);
  await audience.getByRole("button", { name: "People I’ve met", exact: true }).click();
  await form.getByRole("button", { name: "Create", exact: true }).click();
  await expect(page.getByRole("button", { name: "View project Remote controlled ball pit", exact: true })).toBeVisible();
  caption("Created.");
  await checkpoint("created");
  await page.waitForTimeout(1200);
}
