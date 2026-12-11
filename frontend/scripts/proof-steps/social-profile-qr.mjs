import { expect } from "@playwright/test";
import QRCode from "qrcode";

export async function scanProfile(page, { caption, checkpoint }, { platform, raw, label, href }) {
  const qr = await QRCode.toDataURL(raw, { width: 300 });
  await page.evaluate((source) => {
    navigator.mediaDevices.getUserMedia = async () => {
      const canvas = document.createElement("canvas");
      canvas.width = 640;
      canvas.height = 480;
      const ctx = canvas.getContext("2d");
      const image = new Image();
      image.src = source;
      await image.decode();
      let frame = 0;
      const stream = canvas.captureStream(12);
      const timer = setInterval(() => {
        ctx.fillStyle = "#d9d9d9";
        ctx.fillRect(0, 0, canvas.width, canvas.height);
        if (frame++ >= 12) ctx.drawImage(image, 170, 90);
        if (stream.getVideoTracks()[0].readyState === "ended") clearInterval(timer);
      }, 1000 / 12);
      return stream;
    };
  }, qr);
  caption(`Open Add contact and scan a ${platform} profile QR code.`);
  await page.getByRole("button", { name: "Add contact", exact: true }).click();
  await page.getByRole("menuitem", { name: "Add contact", exact: true }).click();
  const form = page.getByRole("region", { name: "Enter a contact" });
  const linked = form.getByRole("button", { name: `${platform} linked: ${label}` });
  await expect(linked).toBeVisible();
  await linked.click();
  await expect(form.getByRole("list", { name: "Linked account details" })).toContainText(`${platform} ${label}`);
  caption(`The contact form shows the linked ${platform} profile.`);
  await checkpoint(`${platform.toLowerCase()}-linked`);
  await form.getByRole("textbox", { name: "Name", exact: true }).pressSequentially("Robin Example", { delay: 50 });
  await form.getByRole("button", { name: "Save contact" }).click();
  const profile = page.getByRole("link", { name: `Open ${platform} ${label}` });
  await expect(profile).toHaveAttribute("href", href);
  await profile.scrollIntoViewIfNeeded();
  caption("The private contact now links to the profile.");
  await checkpoint(`${platform.toLowerCase()}-saved`);
}

export default function steps(page, context) {
  return scanProfile(page, context, {
    platform: "LinkedIn", raw: "https://www.linkedin.com/in/socialhub-example/?fromQR=1",
    label: "socialhub-example", href: "https://www.linkedin.com/in/socialhub-example/",
  });
}
