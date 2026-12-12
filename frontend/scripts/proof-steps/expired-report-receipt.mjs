import { expect } from "@playwright/test";

export default async function (page, { caption, checkpoint }) {
  const receipt = page.getByRole("dialog", { name: "Report post" });
  await expect(receipt.getByRole("heading", { name: "This post doesn’t break the community guidelines" })).toBeVisible();
  await expect(receipt.locator("time")).toHaveAttribute("datetime", "2026-04-15T12:15:00Z");
  await expect(receipt.getByRole("button", { name: "Request human review" })).toHaveCount(0);
  await expect(receipt.getByRole("button", { name: "Block Rowan" })).toBeEnabled();
  caption("An expired report still opens with its original date and outcome.");
  await checkpoint("receipt");
  await receipt.getByRole("button", { name: "Hide this post" }).click();
  await expect(receipt.getByRole("button", { name: "Post hidden" })).toBeDisabled();
  caption("The reporter can hide the post from their feed.");
  await checkpoint("hidden");
}
