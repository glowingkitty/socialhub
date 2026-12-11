import { expect } from "@playwright/test";

// Profile picture likes, replies and history (docs/specs/profile-picture-history.md). Needs a
// test-mode dev server (VITE_SOCIALHUB_TEST=1) for the own-pictures part.
export default async function steps(page, { caption, checkpoint }) {
  await page.addInitScript(() => { window.__socialhubProfileMedia = true; });
  await page.goto(new URL("/people?person=christopher", page.url()).href);

  caption("Someone’s profile picture: swipe through the pictures you may see.");
  await page.getByRole("region", { name: "Profile details" }).getByRole("button", { name: "View profile picture" }).click();
  const viewer = page.getByRole("dialog", { name: "Profile picture" });
  await expect(viewer.getByText("1 of 3")).toBeVisible();
  await page.waitForTimeout(800);
  await viewer.getByRole("button", { name: "Next picture" }).click();
  await expect(viewer.getByText("2 of 3")).toBeVisible();
  await page.waitForTimeout(600);

  caption("Like a past picture: the owner sees who liked it.");
  await viewer.getByRole("button", { name: "Like picture" }).click();
  await page.waitForTimeout(900);
  await checkpoint("viewer-liked");

  caption("Reply: the chat opens with the picture quoted; the message stays end-to-end encrypted.");
  await viewer.getByRole("button", { name: "Reply to picture" }).click();
  await expect(page.getByTestId("picture-reply-draft")).toBeVisible();
  await page.waitForTimeout(700);
  await checkpoint("reply-draft");
  const box = page.getByRole("textbox", { name: "Message" }).last();
  await box.pressSequentially("Love this one!", { delay: 40 });
  await box.press("Enter");
  await page.waitForTimeout(900);
  await checkpoint("reply-sent");

  caption("Your own past pictures: Only me by default; choose who sees each one, or delete it.");
  await page.goto(new URL("/#people", page.url()).href);
  await page.getByRole("button", { name: "Your profile", exact: true }).click();
  await page.getByRole("region", { name: "Profile details" }).getByRole("button", { name: "Change profile pictures" }).click();
  const own = page.getByRole("dialog", { name: "Profile pictures" });
  await own.getByRole("button", { name: /^Past \(/ }).click();
  await page.waitForTimeout(800);
  await checkpoint("own-past");
  await own.getByRole("radio", { name: "Everyone" }).click();
  await page.waitForTimeout(700);
  await own.getByRole("button", { name: /Show who liked it/ }).click();
  await page.waitForTimeout(900);
  await checkpoint("liked-by");
  await page.getByRole("dialog", { name: "Liked by" }).getByRole("button", { name: "Close" }).click();
  await own.getByRole("button", { name: "Delete picture" }).click();
  await expect(own.getByText("No past pictures.")).toBeVisible();
  await page.waitForTimeout(900);
  await checkpoint("deleted");
}
