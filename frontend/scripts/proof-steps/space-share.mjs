import { expect } from "@playwright/test";

// Space detail (web): About bottom with the quiet removal link, People met here, the Events
// explainer, and the shared share sheet. Run with --path "/?panel=space:xhain" --hash spaces.
export default async function (page, { caption, checkpoint }) {
  const space = page.getByRole("region", { name: "Space details", exact: true });
  await expect(space.getByRole("heading", { name: "xHain Hack & Makespace", exact: true })).toBeVisible();
  const removal = space.getByRole("button", { name: "Request removal", exact: true });
  await removal.scrollIntoViewIfNeeded();
  caption("About ends with the map, familiar faces and a small Request removal link.");
  await page.waitForTimeout(1200);
  await checkpoint("about-bottom");

  await space.scrollIntoViewIfNeeded();
  await page.evaluate(() => window.scrollTo(0, 0));
  await space.getByRole("tab", { name: "People met here", exact: true }).click();
  await expect(space.locator(".space-met-list")).toBeVisible();
  caption("People met here: only you see it, worked out on this device.");
  await page.waitForTimeout(1400);
  await checkpoint("people-met-here");

  await space.getByRole("tab", { name: "Events", exact: true }).click();
  await expect(space.getByRole("button", { name: "Create event here" })).toBeVisible();
  caption("Events explains organising here and starts the event form with this Space chosen.");
  await page.waitForTimeout(1400);
  await checkpoint("events-explainer");

  await space.getByRole("tab", { name: "Communities", exact: true }).click();
  await expect(space.locator(".space-explainer")).toBeVisible();
  caption("Communities explains what a community is.");
  await page.waitForTimeout(1200);
  await checkpoint("communities-explainer");

  await space.getByRole("button", { name: "Share", exact: true }).scrollIntoViewIfNeeded();
  await page.evaluate(() => window.scrollTo(0, 0));
  await space.getByRole("button", { name: "Share", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Share space" });
  await expect(sheet.getByRole("textbox", { name: "space link" })).toBeVisible();
  caption("One share sheet: QR code, short link, recent chats.");
  await page.waitForTimeout(1600);
  await checkpoint("share-sheet");
  await sheet.getByRole("button", { name: "Close sharing" }).click();
}
