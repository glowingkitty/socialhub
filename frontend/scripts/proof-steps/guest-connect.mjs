// Proof steps for the guest experience on the real (staging) build, used by proof-capture.mjs
// with --base <staging URL>. The recorded page is guest A: the person glyph, the username and
// consent sheet, the original own profile and Share panel with the connection QR. A second,
// unrecorded browser (guest B) scans that QR, confirms and sends the request; A then sees the
// banner, the People badge and the slim request row, accepts, and chats with B by username.
const pause = (page, ms = 900) => page.waitForTimeout(ms);
const unique = (label) => `${label}_${Date.now().toString(36).slice(-5)}`;

async function acceptSheet(page, username) {
  const sheet = page.getByRole("dialog", { name: /Your profile|Updated terms/ });
  await sheet.waitFor();
  await sheet.getByRole("textbox", { name: "Username" }).pressSequentially(username, { delay: 40 });
  await sheet.getByRole("checkbox", { name: /I accept the Terms of Use/ }).check();
  await pause(page, 500);
  await sheet.getByRole("button", { name: "Continue" }).click();
}

export default async function steps(page, { device, caption, checkpoint }) {
  const me = unique("ari");
  const friend = unique("bea");
  await page.getByRole("button", { name: "Your profile", exact: true }).waitFor();
  caption("The profile button shows a person glyph, not a Guest label.");
  await checkpoint("profile-button");
  await page.getByRole("button", { name: "Your profile", exact: true }).click();
  caption("First a username and the Terms and Privacy consent. No key exists before this.");
  await pause(page);
  await checkpoint("consent-sheet");
  await acceptSheet(page, me);
  caption("The original own profile: portrait, name, Edit profile, Posts with the composer.");
  await page.getByRole("region", { name: "Profile details" }).getByRole("heading", { name: me, level: 1 }).waitFor({ timeout: 30000 });
  await pause(page, 1500);
  await checkpoint("own-profile");
  await page.getByRole("button", { name: "Share your profile" }).first().click();
  caption("Share opens the original share panel with the rotating connection QR.");
  const qr = page.getByRole("img", { name: "Your SocialHub connection QR code" });
  await qr.waitFor({ timeout: 30000 });
  await pause(page, 1200);
  await checkpoint("share-qr");
  const image = await qr.getAttribute("src");

  // Guest B in a separate, unrecorded browser.
  const other = await page.context().browser().newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
  try {
    const b = await other.newPage();
    const base = new URL(page.url());
    await b.goto(`${base.origin}/#people`);
    await b.getByRole("button", { name: "Add contact", exact: true }).click();
    await b.getByLabel("Scan QR from a photo", { exact: true }).setInputFiles({ name: "qr.png", mimeType: "image/png", buffer: Buffer.from(image.split(",")[1], "base64") });
    await b.getByRole("button", { name: "Send connection request" }).click();
    await acceptSheet(b, friend);
    await b.getByRole("heading", { name: "Connection request sent." }).waitFor({ timeout: 30000 });
    caption(`${friend} scanned the code on another phone and sent a request.`);
    const banner = page.getByRole("region", { name: "Notifications" }).getByRole("button", { name: new RegExp(`${friend} wants to connect`) });
    await banner.waitFor({ timeout: 30000 });
    caption("A banner slides in; People shows a badge.");
    await pause(page, 600);
    await checkpoint("request-banner");
    // Tapping the banner opens People with the request list.
    await banner.click();
    const sheet = page.getByRole("dialog", { name: "Connection requests" });
    await sheet.waitFor({ timeout: 15000 });
    caption("Tapping the banner opens the request list.");
    await pause(page, 1200);
    await checkpoint("requests-sheet");
    await page.getByRole("button", { name: "Close connection requests" }).click();
    const row = page.getByRole("button", { name: `${friend} wants to connect`, exact: true });
    await row.waitFor({ timeout: 30000 });
    caption("One slim row above the People grid.");
    await pause(page, 1500);
    await checkpoint("requests-row");
    await row.click();
    await page.getByRole("dialog", { name: "Connection requests" }).getByRole("button", { name: `Accept ${friend}` }).click();
    caption("Accept: both now see each other's username, sent end-to-end encrypted.");
    await pause(page, 1500);
    await page.getByRole("button", { name: "Close connection requests" }).click();
    await page.locator(".people-grid").getByText(friend, { exact: true }).first().waitFor({ timeout: 30000 });
    await pause(page, 1200);
    await checkpoint("connected");
    await page.locator(".people-grid").getByText(friend, { exact: true }).first().click();
    await page.getByRole("region", { name: "Profile details" }).getByRole("button", { name: "Message", exact: true }).click();
    await page.getByRole("button", { name: "Attach a file" }).click({ force: true });
    caption("Files are for accounts; guests send end-to-end encrypted text.");
    await pause(page, 1200);
    await page.getByRole("textbox", { name: "Message", exact: true }).pressSequentially("Hi! Nice to meet you", { delay: 40 });
    await page.getByRole("button", { name: "Send", exact: true }).click();
    await page.getByRole("log", { name: "Messages" }).getByText("Hi! Nice to meet you").waitFor({ timeout: 30000 });
    await pause(page, 1200);
    await checkpoint("chat");
    if (device === "phone") {
      await b.goto(`${base.origin}/#people`);
      await b.locator(".people-grid").getByText(me, { exact: true }).first().waitFor({ timeout: 30000 });
    }
  } finally {
    await other.close();
  }
}
