import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: "Add contact", exact: true }).click();
  await page.getByRole("menuitem", { name: "Add contact", exact: true }).click();
  await page.getByRole("button", { name: "Add a contact manually" }).click();
  const form = page.getByRole("region", { name: "Enter a contact" });
  const photo = Buffer.from(await page.evaluate(async () => {
    const canvas = Object.assign(document.createElement("canvas"), { width: 480, height: 600 });
    const drawing = canvas.getContext("2d");
    drawing.fillStyle = "#167b80";
    drawing.fillRect(0, 0, canvas.width, canvas.height);
    drawing.fillStyle = "#d27b32";
    drawing.beginPath();
    drawing.arc(240, 260, 130, 0, Math.PI * 2);
    drawing.fill();
    const blob = await new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg"));
    return [...new Uint8Array(await blob.arrayBuffer())];
  }));
  await form.getByLabel("Take or choose a photo of you two").setInputFiles({ name: "contact.jpg", mimeType: "image/jpeg", buffer: photo });
  await form.getByRole("textbox", { name: "Name", exact: true }).fill("Robin Example");
  await form.getByRole("button", { name: "Save contact" }).click();
  const portrait = page.getByRole("button", { name: "Change profile pictures" });
  await expect(portrait).toBeVisible();
  caption("Tap the contact’s portrait to expand it.");
  await portrait.click();
  const viewer = page.getByRole("dialog", { name: "Profile picture" });
  await expect(viewer).toHaveAttribute("data-transition", "open");
  caption("The picture uses the viewport with controls overlaid.");
  await checkpoint("fullscreen");
  await page.waitForTimeout(1400);
  caption("Closing the viewer returns the picture to the portrait.");
  await viewer.getByRole("button", { name: "Close", exact: true }).click();
  await expect(viewer).toHaveCount(0);
  await expect(portrait).toBeVisible();
}
