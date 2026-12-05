import { expect } from "@playwright/test";

export async function generatedPostPhoto(page) {
  const data = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement("canvas"), { width: 480, height: 300 });
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = "#eab971";
    ctx.fillRect(0, 0, 480, 300);
    ctx.fillStyle = "#367a71";
    ctx.fillRect(0, 175, 480, 125);
    ctx.fillStyle = "#fff2d4";
    ctx.beginPath();
    ctx.arc(322, 93, 52, 0, 2 * Math.PI);
    ctx.fill();
    ctx.fillStyle = "#ba5c49";
    ctx.fillRect(86, 138, 118, 115);
    return canvas.toDataURL("image/png").split(",")[1];
  });
  return { name: "generated-harbour.png", mimeType: "image/png", buffer: Buffer.from(data, "base64") };
}

export default async function discovery(page, { caption, checkpoint }) {
  const main = page.locator("#main-content");
  const composer = main.getByRole("form", { name: "Create a post" });
  const field = composer.getByRole("textbox", { name: "Your post" });
  const pinned = main.locator("[data-pinned-post]");
  const plus = page.locator(".app-shell > .add-fab");
  await expect(composer).toBeVisible();
  await expect(main.locator("[data-latest-own] .group-title")).toHaveText("Your latest post");
  await expect(main.locator("[data-author-id=me]")).toHaveCount(1);
  caption("Posts starts with a compact composer and your latest post.");
  await page.waitForTimeout(950);
  await plus.click();
  await expect(field).toBeFocused();
  await field.pressSequentially("A colour study from my sketchbook.", { delay: 27 });
  const picker = page.waitForEvent("filechooser");
  await composer.getByRole("button", { name: "Add photos or a video" }).click();
  await (await picker).setFiles(await generatedPostPhoto(page));
  await expect(composer.getByAltText("Photo preview")).toBeVisible();
  await expect(composer.getByRole("button", { name: "Post", exact: true })).toBeEnabled();
  caption("Choose a photo and review the attachment before publishing.");
  await checkpoint?.("composer");
  await page.waitForTimeout(850);
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  await expect(pinned).toContainText("A colour study from my sketchbook.");
  await expect(pinned).toHaveAttribute("data-post-highlight", "true");
  await expect(page).toHaveURL(/\/#posts$|\/\?theme=light#posts$/);
  await expect(pinned.locator("[data-latest-thumb] img")).toHaveAttribute("src", /^blob:/);
  const id = await pinned.getAttribute("data-post-id");
  await pinned.scrollIntoViewIfNeeded();
  caption("The new post becomes your latest post, with its photo, while you stay on Posts.");
  await checkpoint?.("pinned");
  await page.waitForTimeout(1200);

  await page.locator(".app-shell .my-profile").click();
  const profile = page.getByRole("region", { name: "Profile details" });
  await profile.locator(".profile-view-controls .grid-fab").click();
  const tile = profile.locator(`.post-grid-tile[data-post-id="${id}"]`);
  await expect(tile).toBeVisible();
  await tile.scrollIntoViewIfNeeded();
  await expect(page.getByText("Post shared.", { exact: true })).toBeHidden();
  caption("Your profile grid uses a thumbnail of the photo.");
  await checkpoint?.("grid");
  await page.waitForTimeout(1200);
  await tile.click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  await expect(viewer).toContainText("A colour study from my sketchbook.");
  caption("The thumbnail opens the full-screen viewer with the caption.");
  await page.waitForTimeout(1150);
  await viewer.getByRole("button", { name: "Close fullscreen media" }).click();
  await expect(viewer).toHaveCount(0);
  await expect(tile).toBeVisible();
  caption("Close the viewer to return to your profile grid.");
}
