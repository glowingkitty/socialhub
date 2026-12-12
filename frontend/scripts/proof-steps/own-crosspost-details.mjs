import { expect } from "@playwright/test";

export default async function ownCrosspostDetails(page, { caption, checkpoint }) {
  const destination = "https://example.test/instagram/post/1";
  await page.context().route(destination, route => route.fulfill({ body: "Synthetic Instagram post destination" }));
  const details = page.getByRole("button", { name: "Post details" });
  await expect(details).toBeVisible();
  caption("Open the author’s post details.");
  await details.click();
  const panel = page.getByRole("dialog", { name: "Post details" });
  await expect(panel.getByText("Only you see this")).toBeVisible();
  await expect(panel.locator(".crosspost-platform-icon")).toHaveCount(5);
  await expect(panel.locator("[data-status=sent] .crosspost-delivery-state")).toHaveCount(0);
  caption("Each row shows the account and platform. Unfinished deliveries keep their status.");
  await checkpoint("details");

  const open = panel.getByRole("button", { name: "Open post on Instagram · @ada.makes" });
  await open.focus();
  await page.waitForTimeout(800);
  const [popup] = await Promise.all([page.waitForEvent("popup"), open.press("Enter")]);
  await expect(popup).toHaveURL(destination);
  await popup.close();
  caption("Open launches the selected post in a new tab.");
}
