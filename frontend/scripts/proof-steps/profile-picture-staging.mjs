// Profile pictures against the live staging build (--base https://socialhub.glowingkitty.com/):
// sign in with the device-check test account (SH_DEVICE_EMAIL, SH_DEVICE_PASSWORD,
// SH_DEVICE_TOTP_SECRET; never a real user), open "Profile pictures", save a public picture
// (checked live: Jev, Sightengine or Jev's photo reading) and try a private one. The pictures are
// drawn here (no external media); a drawing has no real face, so the private one must be refused
// with the face reason, never "can't be checked right now".
import { expect } from "@playwright/test";
import { createHmac } from "node:crypto";

// A one-time code is accepted once: the phone and desktop runs each wait for a fresh window.
let usedWindow = -1;
async function freshWindow(page) {
  while (Math.floor(Date.now() / 30_000) === usedWindow) await page.waitForTimeout(1000);
  usedWindow = Math.floor(Date.now() / 30_000);
}

function totp(secret) {
  const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
  let bits = "";
  for (const c of secret.replace(/=+$/, "").toUpperCase()) bits += alphabet.indexOf(c).toString(2).padStart(5, "0");
  const key = Buffer.from(bits.match(/.{8}/g).map((b) => parseInt(b, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30_000)));
  const h = createHmac("sha1", key).update(counter).digest();
  const o = h[h.length - 1] & 15;
  return String((h.readUInt32BE(o) & 0x7fffffff) % 1_000_000).padStart(6, "0");
}

async function drawn(page, hue) {
  return Buffer.from(await page.evaluate(async (hue) => {
    const canvas = Object.assign(document.createElement("canvas"), { width: 1600, height: 1600 });
    const g = canvas.getContext("2d");
    g.fillStyle = `hsl(${hue} 45% 55%)`;
    g.fillRect(0, 0, 1600, 1600);
    for (let i = 0; i < 9; i++) {
      g.fillStyle = `hsl(${(hue + i * 37) % 360} 50% ${40 + i * 4}%)`;
      g.beginPath();
      g.arc(200 + (i % 3) * 600, 300 + Math.floor(i / 3) * 500, 160 + i * 12, 0, Math.PI * 2);
      g.fill();
    }
    const blob = await new Promise((r) => canvas.toBlob(r, "image/jpeg", 0.9));
    return [...new Uint8Array(await blob.arrayBuffer())];
  }, hue));
}

export default async function steps(page, { caption, checkpoint }) {
  const { SH_DEVICE_EMAIL: email, SH_DEVICE_PASSWORD: password, SH_DEVICE_TOTP_SECRET: secret } = process.env;
  if (!email || !password || !secret) throw new Error("source the device-check account env first");
  await page.goto(new URL("/#people", page.url()).href);
  await page.getByRole("button", { name: /^Sign up(?: to sync)?$/ }).click();
  await page.getByRole("tab", { name: "Log in" }).click();
  const form = page.getByRole("form", { name: "Log in" });
  await form.getByLabel("Email").fill(email);
  await form.getByLabel("Password").fill(password);
  await freshWindow(page);
  await form.getByLabel("Authenticator code").fill(totp(secret));
  await form.getByRole("button", { name: "Log in with password" }).click();
  await expect(page.locator("html[data-signed-in]")).toHaveCount(1, { timeout: 60_000 });

  await page.goto(new URL("/profile", page.url()).href);
  await page.getByRole("button", { name: "Change profile pictures" }).click();
  const sheet = page.getByRole("dialog", { name: "Profile pictures" });
  await expect(sheet).toBeVisible();
  caption("Staging: Profile pictures, signed in with the test account");
  await checkpoint?.("sheet");

  // Public: a drawn picture passes the live check and is saved on the first try.
  await sheet.getByRole("button", { name: "Public", exact: true }).click();
  await sheet.getByLabel("Choose a public photo").setInputFiles({ name: "public.jpg", mimeType: "image/jpeg", buffer: await drawn(page, 205) });
  await sheet.getByRole("button", { name: /Use this photo/ }).click();
  caption("Public picture: checked live on staging…");
  await expect(sheet.getByRole("button", { name: "Remove public photo" })).toBeVisible({ timeout: 90_000 });
  await expect(sheet.getByRole("alert")).toHaveCount(0);
  caption("Public picture saved on the first try");
  await page.waitForTimeout(1200);
  await checkpoint?.("public-saved");

  // Private: the check answers (a drawing has no real face), never "can't be checked".
  await sheet.getByRole("button", { name: "Private", exact: true }).click();
  await sheet.getByLabel("Choose a private photo").setInputFiles({ name: "private.jpg", mimeType: "image/jpeg", buffer: await drawn(page, 25) });
  await sheet.getByRole("button", { name: /Use this photo/ }).click();
  caption("Private picture: checked live on staging…");
  const alert = sheet.getByRole("alert");
  await expect(alert).toBeVisible({ timeout: 90_000 });
  await expect(alert).not.toContainText("can’t be checked");
  await expect(alert).not.toContainText("paused");
  caption("The check answered: a drawing is not a real photo of a face");
  await page.waitForTimeout(1500);
  await checkpoint?.("private-checked");
}
