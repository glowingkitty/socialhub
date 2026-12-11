import { expect } from "@playwright/test";

export default async function (page, { checkpoint, caption }) {
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  await expect(viewer).toBeVisible();
  await viewer.getByRole("button", { name: "Share", exact: true }).click();
  const qr = viewer.getByRole("img", { name: "QR code for this post" });
  await expect(qr).toBeInViewport({ ratio: 1 });
  caption("Open Share from fullscreen and see the QR code without scrolling.");
  await checkpoint("qr");
  await viewer.getByRole("button", { name: "Close sharing" }).click();
  await viewer.getByRole("button", { name: "Post options" }).click();
  await page.getByRole("menuitem", { name: "Report post" }).click();
  await expect(page.getByRole("dialog", { name: "Report post" })).toBeVisible();
  caption("Open Report post from the fullscreen options.");
}
