import { expect } from "@playwright/test";
import QRCode from "qrcode";

export default async function steps(page, { caption, checkpoint }) {
  const raw = "https://www.linkedin.com/in/socialhub-example/?fromQR=1";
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
  caption("Open Add contact and point the camera at a LinkedIn profile QR code.");
  await page.getByRole("button", { name: "Add contact", exact: true }).click();
  const form = page.getByRole("region", { name: "Enter a contact" });
  const linked = form.getByRole("button", { name: "LinkedIn linked: socialhub-example" });
  await expect(linked).toBeVisible();
  await linked.click();
  await expect(form.getByRole("list", { name: "Linked account details" })).toContainText("LinkedIn socialhub-example");
  caption("The scan adds the LinkedIn profile to the contact form.");
  await checkpoint("linkedin-linked");
  await form.getByRole("textbox", { name: "Name", exact: true }).pressSequentially("Robin Example", { delay: 50 });
  await form.getByRole("button", { name: "Save contact" }).click();
  const profile = page.getByRole("link", { name: "Open LinkedIn socialhub-example" });
  await expect(profile).toHaveAttribute("href", "https://www.linkedin.com/in/socialhub-example/");
  await profile.scrollIntoViewIfNeeded();
  caption("The private contact now links to the profile.");
  await checkpoint("linkedin-saved");
}
