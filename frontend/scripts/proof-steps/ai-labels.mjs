import { expect } from "@playwright/test";

// AI labels on profile media (owner, 5 Dec 2026). Needs a test-mode dev server
// (VITE_SOCIALHUB_TEST=1): the test stand-in for profile uploads labels every upload AI generated
// (src/lib/backend/test-profile-media.ts, __socialhubProfileMediaAi).
async function picture(page) {
  return Buffer.from(await page.evaluate(async () => {
    const canvas = Object.assign(document.createElement("canvas"), { width: 1200, height: 900 });
    const g = canvas.getContext("2d");
    g.fillStyle = "#167b80";
    g.fillRect(0, 0, 1200, 900);
    g.fillStyle = "#d27b32";
    g.beginPath();
    g.arc(600, 450, 260, 0, Math.PI * 2);
    g.fill();
    const blob = await new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.92));
    return [...new Uint8Array(await blob.arrayBuffer())];
  }));
}

export default async function steps(page, { caption, checkpoint }) {
  await page.addInitScript(() => { window.__socialhubProfileMedia = true; window.__socialhubProfileMediaAi = true; });
  await page.reload();
  await page.getByRole("button", { name: "Your profile", exact: true }).click();
  const details = page.getByRole("region", { name: "Profile details" });
  const photo = { name: "ai.jpg", mimeType: "image/jpeg", buffer: await picture(page) };

  caption("An AI-generated private picture is refused: only Choose another and Cancel.");
  await details.getByRole("button", { name: "Change profile pictures" }).click();
  const viewer = page.getByRole("dialog", { name: "Profile pictures" });
  await viewer.getByLabel("Choose a private photo").setInputFiles(photo);
  await viewer.getByRole("button", { name: "Use this photo" }).click();
  await expect(viewer.getByRole("alert")).toContainText("recognise you");
  await page.waitForTimeout(900);
  await checkpoint("private-rejected");
  await viewer.getByRole("button", { name: "Cancel" }).click();

  caption("An AI public picture: the post viewer’s AI label top right in full screen.");
  await viewer.getByRole("button", { name: "Public", exact: true }).click();
  await viewer.getByLabel("Choose a public photo").setInputFiles(photo);
  await viewer.getByRole("button", { name: "Use this photo" }).click();
  await expect(viewer.locator(".av-heading .viewer-ai")).toBeVisible();
  await page.waitForTimeout(900);
  await checkpoint("picture-full-screen");
  await viewer.getByRole("button", { name: "Close", exact: true }).click();
  await expect(viewer).toHaveCount(0);

  caption("In the header: the AI icon centred on the circle’s bottom edge.");
  await expect(details.locator(".portrait-ai")).toBeVisible();
  await page.waitForTimeout(900);
  await checkpoint("picture-header");

  caption("An AI background: the icon at the top centre; full screen shows the label top right.");
  await details.getByRole("button", { name: "Change background" }).click();
  const sheet = page.getByRole("dialog", { name: "Backgrounds" });
  await sheet.getByLabel("Choose a private background").setInputFiles(photo);
  await sheet.getByRole("button", { name: "Use this picture" }).click();
  await expect(sheet.locator(".av-heading .viewer-ai")).toBeVisible();
  await page.waitForTimeout(900);
  await checkpoint("background-full-screen");
  await sheet.getByRole("button", { name: "Close", exact: true }).click();
  await expect(details.locator(".header-ai")).toBeVisible();
  await page.waitForTimeout(900);
  await checkpoint("background-header");
}
