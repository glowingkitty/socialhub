import { expect, test } from "@playwright/test";
import { eventForm } from "../gathering-forms";
import { inNewLook } from "../refined";

const shot = (name: string, project: string) => process.env.PICTURES ? { path: `${process.env.PICTURES}/${name}-${project}.png` } : undefined;

test.use({ colorScheme: "dark" });

test("the host sees three people, then all, and decides one or all", async ({ page }, info) => {
  await page.goto("/dev/preview/HostRequests?chrome=0");
  const sheet = page.getByRole("dialog", { name: "24 guests want to join" });
  await expect(sheet.getByRole("listitem")).toHaveCount(3);
  await expect(sheet.getByRole("button", { name: "Let Robin in" })).toBeVisible();
  await expect(sheet.getByRole("switch", { name: "From now on, only people with Plus" })).not.toBeChecked();
  if (shot("", "")) await page.screenshot(shot("host-list", info.project.name));
  await sheet.getByRole("button", { name: "Show all 24" }).click();
  await expect(sheet.getByRole("listitem")).toHaveCount(24);
  await expect(sheet.getByRole("button", { name: "Show all 24" })).toHaveCount(0);
  await expect(sheet.getByRole("button", { name: "Let all 24 in" })).toBeEnabled();
  await expect(sheet.getByRole("button", { name: "Decline all" })).toBeEnabled();
});

test("one person needs no buttons for all", async ({ page }) => {
  await page.goto("/dev/preview/HostRequests?chrome=0&variant=one");
  await expect(page.getByRole("dialog", { name: "1 guest wants to join" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Decline all" })).toHaveCount(0);
});

test("who can join stands at the top of the sign-up page", async ({ page }, info) => {
  await page.goto("/dev/preview/EventComposer?chrome=0");
  test.skip(!(await inNewLook(page)), "the sheet of the design people get");
  await (await eventForm(page)).to("signup");
  const choice = page.getByRole("group", { name: "Who can join?" });
  await expect(choice.getByRole("button", { name: /^Everyone/ })).toHaveAttribute("aria-pressed", "true");
  await choice.getByRole("button", { name: /^People with Plus/ }).click();
  await expect(choice.getByRole("button", { name: /^Everyone/ })).toHaveAttribute("aria-pressed", "false");
  if (shot("", "")) await page.screenshot(shot("host-settings", info.project.name));
});
