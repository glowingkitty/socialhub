// Proof steps for the real-backend test build (VITE_BACKEND_MODE=real): sign up with the emailed
// code, add a contact with a photo (encrypted and synced by the WASM core), then the account
// sheet with sync state and the core's load time. Needs a local server in development mode.
//   node frontend/scripts/proof-capture.mjs --name web-core --hash people \
//        --steps frontend/scripts/proof-steps/web-core.mjs --base http://localhost:5188/
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import QRCode from "qrcode";

const mailbox = path.resolve(process.cwd().endsWith("frontend") ? ".." : ".", ".local/development-mailbox");
async function code(email) {
  for (let i = 0; i < 50; i++) {
    const hit = existsSync(mailbox) && readdirSync(mailbox)
      .map((f) => path.join(mailbox, f))
      .map((f) => ({ t: statSync(f).mtimeMs, m: JSON.parse(readFileSync(f, "utf8")) }))
      .filter((x) => x.m.email === email && typeof x.m.code === "string")
      .sort((a, b) => b.t - a.t)[0];
    if (hit) return hit.m.code;
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error("no code");
}
const pause = (page, ms = 700) => page.waitForTimeout(ms);
async function type(locator, text) {
  await locator.click();
  await locator.pressSequentially(text, { delay: 25 });
}

export default async function (page, { device }) {
  const id = `proof${device}${Date.now().toString(36)}`;
  const email = `${id}@example.test`;
  await page.getByRole("tab", { name: "Sign up" }).waitFor({ timeout: 30000 });
  await pause(page);
  await page.getByRole("tab", { name: "Sign up" }).click();
  const form = page.getByRole("form", { name: "Sign up" });
  await type(form.getByLabel("Email"), email);
  await form.getByRole("button", { name: "Send code" }).click();
  await type(form.getByLabel("Code from the email"), await code(email));
  await type(form.getByLabel("Username"), id.slice(0, 20));
  await type(form.getByLabel("Password"), "correct horse battery staple 42");
  await pause(page, 400);
  await form.getByRole("button", { name: "Create account" }).click();
  await page.getByRole("button", { name: "Account (test build)" }).waitFor({ timeout: 30000 });
  await pause(page, 1200);

  await page.getByRole("button", { name: "Add contact", exact: true }).click();
  await page.getByRole("menuitem", { name: "Add contact", exact: true }).click();
  await pause(page);
  await page.getByRole("button", { name: "Add a contact manually" }).click();
  const contact = page.getByRole("region", { name: "Enter a contact" });
  await contact.getByLabel("Take or choose a photo of you two").setInputFiles({ name: "us.png", mimeType: "image/png", buffer: await QRCode.toBuffer("photo of Robin", { width: 300, color: { dark: "#253b32", light: "#f2dfd2" } }) });
  await type(contact.getByLabel("Name", { exact: true }), "Robin Lee");
  await type(contact.getByLabel("Phone number"), "+49 151 2345678");
  await pause(page, 500);
  await contact.getByRole("button", { name: "Save contact" }).click();
  await page.getByRole("region", { name: "Contact details" }).getByRole("heading", { name: "Robin Lee" }).waitFor();
  await pause(page, 1800);

  await page.getByRole("button", { name: "Account (test build)" }).click();
  await page.getByRole("dialog", { name: "Account" }).getByText("All synced").waitFor({ timeout: 20000 });
  await pause(page, 2000);
}
