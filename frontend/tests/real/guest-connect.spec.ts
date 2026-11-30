import { expect, test, type Page } from "@playwright/test";
import { PASSWORD, acceptProfileSheet, account, enrollAuthenticator, guestName, logIn, mailCode, opened, showToCamera, signUp, skipProfilePhotos } from "./backend";
import { proofCaptions } from "./proof";

const LEGAL_VERSIONS = { terms: "2026-11-29-draft", privacy: "2026-11-29-draft" };

/** The rotating connection QR from the original Share panel, as PNG bytes. */
async function qrBytes(page: Page) {
  const qr = page.getByRole("img", { name: "Your SocialHub connection QR code" });
  await expect(qr).toBeVisible({ timeout: 30000 });
  const image = await qr.getAttribute("src");
  expect(image).toMatch(/^data:image\/png;base64,/);
  return Buffer.from(image!.split(",")[1], "base64");
}
const banners = (page: Page) => page.getByRole("region", { name: "Notifications" });

test("two guests connect by QR, exchange names end-to-end and chat @phone", async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const ari = guestName("ari");
  const bea = guestName("bea");
  const other = await browser.newPage({ viewport: { width: 1440, height: 900 }, isMobile: false, hasTouch: false });
  try {
    // Bea (desktop) opens her own profile: the name and consent sheet comes first.
    await other.goto("/#people");
    await opened(other);
    await other.getByRole("button", { name: "Your profile", exact: true }).click();
    await acceptProfileSheet(other, bea);
    const consent = JSON.parse((await other.evaluate(() => localStorage.getItem("socialhub-consent")))!);
    expect(consent).toMatchObject(LEGAL_VERSIONS);
    expect(Date.parse(consent.acceptedAt)).toBeGreaterThan(Date.now() - 120_000);
    // The original own-profile screen: portrait, name, Edit profile, Posts tab with the composer.
    const own = other.getByRole("region", { name: "Profile details" });
    await expect(own.getByRole("heading", { name: bea, level: 1 })).toBeVisible();
    await expect(own.getByRole("img", { name: bea })).toBeVisible();
    await expect(own.getByRole("button", { name: "Edit profile" })).toBeVisible();
    await expect(own.getByRole("tab", { name: "Posts" })).toHaveAttribute("aria-selected", "true");
    await expect(own.getByRole("form", { name: "Create a post" })).toBeVisible();
    await other.screenshot({ path: info.outputPath("guest-own-profile-desktop.png") });
    // Share opens the original share panel with the rotating, signed connection QR.
    await other.getByRole("button", { name: "Share your profile" }).first().click();
    const share = other.getByRole("region", { name: "Share profile" });
    await expect(share).toBeVisible();
    await expect(other.getByRole("heading", { name: "Share your QR" })).toHaveCount(0);
    // Guests have no public username: no handle under the QR.
    await expect(share.locator(".profile-link")).toHaveText("socialhub");
    const qr = await qrBytes(other);
    await other.screenshot({ path: info.outputPath("guest-share-desktop.png") });
    captions.endStep("A guest enters their name, accepts the terms and shares the original profile QR.");

    // Ari (phone) scans it: the plus opens the camera, and the scan continues in the contact
    // form, prefilled from Bea's private profile. Saving sends the request.
    await page.goto("/#people");
    await opened(page);
    await showToCamera(page, qr);
    await page.getByRole("button", { name: "Add contact", exact: true }).click();
    // Reading Bea's private profile needs this device's identity: the name sheet comes first.
    await acceptProfileSheet(page, ari);
    await expect(page.getByRole("textbox", { name: "Name", exact: true })).toHaveValue(bea, { timeout: 30000 });
    await page.screenshot({ path: info.outputPath("guest-prefilled-phone.png") });
    await page.getByRole("button", { name: "Save and send request" }).click();
    await showToCamera(page, null);
    await expect(page.getByRole("heading", { name: "Connection request sent." })).toBeVisible({ timeout: 30000 });
    captions.endStep("The other guest scans it, enters their name and sends the request.");

    // Bea: a banner, the People tab badge and one slim row above the grid.
    await expect(banners(other).getByRole("button", { name: new RegExp(`${ari} wants to connect`) })).toBeVisible({ timeout: 30000 });
    await expect(other.getByTestId("people-badge").first()).toContainText("1");
    await other.getByRole("button", { name: "Close share profile" }).click();
    const row = other.getByRole("button", { name: `${ari} wants to connect`, exact: true });
    await expect(row).toBeVisible();
    expect((await row.boundingBox())!.height).toBeLessThanOrEqual(56);
    const firstCard = other.locator(".people-grid .profile-card").first();
    await expect(firstCard).toBeInViewport();
    await other.screenshot({ path: info.outputPath("guest-requests-row-desktop.png") });
    await row.click();
    const requests = other.getByRole("dialog", { name: "Connection requests" });
    await requests.getByRole("button", { name: `Accept ${ari}` }).click();
    await expect(requests.getByRole("status")).toHaveText(`Connected with ${ari}.`);
    await requests.getByRole("button", { name: "Close connection requests" }).click();
    await expect(other.getByTestId("people-badge")).toHaveCount(0);
    await expect(other.locator(".people-grid").getByText(ari, { exact: true }).first()).toBeVisible({ timeout: 30000 });
    captions.endStep("The shower gets a banner, a badge and one slim request row, and accepts.");

    // Ari: the acceptance banner, Bea's name in People, then an encrypted text chat.
    await expect(banners(page).getByRole("button", { name: new RegExp(`${bea} accepted your request`) })).toBeVisible({ timeout: 30000 });
    await page.screenshot({ path: info.outputPath("guest-accepted-banner-phone.png") });
    await page.goto("/#people");
    await page.locator(".people-grid").getByText(bea, { exact: true }).first().click();
    const profile = page.getByRole("region", { name: "Profile details" });
    await expect(profile.getByRole("heading", { name: bea, level: 1 })).toBeVisible();
    await profile.getByRole("button", { name: "Message", exact: true }).click();
    const attach = page.getByRole("button", { name: "Attach a file" });
    await expect(attach).toHaveAttribute("aria-disabled", "true");
    await attach.click({ force: true }); // aria-disabled stays tappable to explain why
    await expect(page.locator(".attach-hint.shown")).toHaveText("Create an account to send files");
    // A tooltip, not a fixture: gone after about 3 seconds (Marco, 30 Nov 2026).
    await expect(page.locator(".attach-hint.shown")).toHaveCount(0, { timeout: 5000 });
    await page.getByRole("textbox", { name: "Message", exact: true }).fill("Encrypted hello from a guest");
    await page.getByRole("button", { name: "Send", exact: true }).click();
    await expect(page.getByRole("log", { name: "Messages" }).getByText("Encrypted hello from a guest")).toBeVisible();
    await page.screenshot({ path: info.outputPath("guest-chat-phone.png") });

    // Bea is elsewhere: a message banner, and the chat is titled with Ari's name.
    await expect(banners(other).getByRole("button", { name: new RegExp(`New message: ${ari}.*Encrypted hello from a guest`) })).toBeVisible({ timeout: 30000 });
    await other.goto("/#chats");
    await other.getByRole("button", { name: `Open conversation with ${ari}` }).click();
    await expect(other.getByRole("log", { name: "Messages" }).getByText("Encrypted hello from a guest")).toBeVisible();
    await page.goto("/#chats");
    await expect(page.getByRole("button", { name: `Open conversation with ${bea}` })).toBeVisible();
    captions.endStep("Both see each other's name in People and Chats; files stay account-only.");

    // A changed name travels end-to-end to the connection (guests edit only their name).
    await page.getByRole("button", { name: "Your profile", exact: true }).click();
    await page.getByRole("region", { name: "Profile details" }).getByRole("button", { name: "Edit profile" }).click();
    const renamed = `${ari}x`.slice(0, 40);
    await expect(page.getByRole("dialog", { name: "Edit profile" }).getByRole("textbox", { name: "Username" })).toHaveCount(0);
    await page.getByRole("dialog", { name: "Edit profile" }).getByRole("textbox", { name: "Private name" }).fill(renamed);
    await page.getByRole("dialog", { name: "Edit profile" }).getByRole("button", { name: "Save", exact: true }).click();
    await other.goto("/#people");
    await expect(other.locator(".people-grid").getByText(renamed, { exact: true }).first()).toBeVisible({ timeout: 30000 });
    captions.endStep("A changed name reaches the connection, end-to-end encrypted.");
    await captions.save();
  } finally {
    await other.close();
  }
});

test("an account and a guest connect the same way @phone", async ({ page, browser }) => {
  test.setTimeout(180_000);
  const a = account("acctqr");
  const guest = guestName("gina");
  await signUp(page, a);
  await page.getByRole("button", { name: "Share your profile" }).first().click();
  const qr = await qrBytes(page);
  const other = await browser.newPage();
  try {
    await other.goto("/#people");
    await opened(other);
    await showToCamera(other, qr);
    await other.getByRole("button", { name: "Add contact", exact: true }).click();
    await acceptProfileSheet(other, guest);
    await other.getByRole("button", { name: "Save and send request" }).click({ timeout: 30000 });
    await showToCamera(other, null);
    await expect(other.getByRole("heading", { name: "Connection request sent." })).toBeVisible({ timeout: 30000 });
    await page.goto("/#people");
    await page.getByRole("button", { name: `${guest} wants to connect`, exact: true }).click({ timeout: 30000 });
    await page.getByRole("dialog", { name: "Connection requests" }).getByRole("button", { name: `Accept ${guest}` }).click();
    await page.getByRole("button", { name: "Close connection requests" }).click();
    await expect(page.locator(".people-grid").getByText(guest, { exact: true }).first()).toBeVisible({ timeout: 30000 });
    await other.goto("/#people");
    await expect(other.locator(".people-grid").getByText(a.username, { exact: true }).first()).toBeVisible({ timeout: 30000 });
    // Accounts may attach files.
    await page.locator(".people-grid").getByText(guest, { exact: true }).first().click();
    await page.getByRole("region", { name: "Profile details" }).getByRole("button", { name: "Message", exact: true }).click();
    await expect(page.getByRole("button", { name: "Attach a file" })).not.toHaveAttribute("aria-disabled", "true");
  } finally {
    await other.close();
  }
});

test("signup checks the chosen username globally and suggests free ones @phone", async ({ page, browser }) => {
  test.setTimeout(180_000);
  const taken = account("taken");
  const first = await browser.newPage();
  try {
    await signUp(first, taken);
  } finally {
    await first.close();
  }
  // A guest (name only) who then picks a username that is already an account name.
  await page.goto("/#people");
  await opened(page);
  await page.getByRole("button", { name: "Your profile", exact: true }).click();
  await acceptProfileSheet(page, taken.username);
  await page.getByRole("button", { name: /^Sign up(?: to sync)?$/ }).first().click();
  const form = page.getByRole("form", { name: "Sign up" });
  const me = account("upgrade");
  await form.getByLabel("Email").fill(me.email);
  const after = Date.now();
  await form.getByRole("button", { name: "Send code" }).click();
  await form.getByLabel("Code from the email").fill(await mailCode(me.email, after));
  const username = form.getByRole("textbox", { name: "Username" });
  // Guests have no username to carry over: the public one is chosen here.
  await expect(username).toHaveValue("");
  await username.fill(taken.username);
  await expect(form.getByText(`${taken.username} is already taken.`)).toBeVisible({ timeout: 15000 });
  const suggestions = form.getByRole("group", { name: "Available usernames" }).getByRole("button");
  await expect(suggestions.first()).toBeVisible();
  const suggestion = (await suggestions.first().textContent())!;
  await suggestions.first().click();
  await expect(username).toHaveValue(suggestion);
  await expect(form.getByText(`${suggestion} is available.`)).toBeVisible({ timeout: 15000 });
  await form.getByLabel("Password").fill(PASSWORD);
  await form.getByRole("button", { name: "Create account" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-signed-in", suggestion, { timeout: 30000 });
  // The name from the guest phase is kept in step 1.
  await expect(page.getByRole("dialog", { name: "Introduce yourself" }).getByRole("textbox", { name: "Private name" })).toHaveValue(taken.username);
  await skipProfilePhotos(page, suggestion);
  // The same identity carries on; an authenticator login on a fresh browser reaches it.
  const secret = await enrollAuthenticator(page);
  const fresh = await browser.newPage();
  try {
    await logIn(fresh, { ...me, username: suggestion }, secret);
  } finally {
    await fresh.close();
  }
});
