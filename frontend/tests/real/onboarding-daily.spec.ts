import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";
import { acceptProfileSheet, account, guestName, mailCode, opened, skipProfilePhotos } from "./backend";
import { proofCaptions } from "./proof";

test("email signup and guest scan open the profile; Message starts a chat and calls @phone", async ({ page, browser }, info) => {
  test.setTimeout(260_000);
  const captions = proofCaptions(info);
  const owner = account("daily");
  const guestNameText = guestName("dailyguest");
  const other = await browser.newContext({
    viewport: { width: 1440, height: 900 },
    permissions: ["microphone", "camera"],
  });
  const guest = await other.newPage();
  try {
    await page.goto("/#people");
    await opened(page);
    await page.getByRole("button", { name: "Sign up", exact: true }).click();
    const form = page.getByRole("form", { name: "Sign up" });
    await form.getByLabel("Email", { exact: true }).fill(owner.email);
    const after = Date.now();
    await form.getByRole("button", { name: "Send code" }).click();
    await form.getByLabel("Code from the email").fill(await mailCode(owner.email, after));
    await form.getByRole("button", { name: "Create account" }).click();
    await expect(form.getByRole("alert")).toContainText("Use at least 3 characters");
    await form.getByLabel("Username").fill(owner.username);
    await form.getByLabel("Password", { exact: true }).fill("Password123!");
    await form.getByLabel("Confirm password", { exact: true }).fill("Password123!");
    await expect(form.getByRole("status")).toContainText("This password is too common");
    await form.getByRole("button", { name: "Create account" }).click();
    await expect(form.getByRole("alert")).toContainText("This password is too common");
    await form.getByLabel("Password", { exact: true }).fill(owner.password);
    await form.getByRole("button", { name: "Create account" }).click();
    await expect(form.getByRole("alert")).toContainText("The passwords don’t match.");
    await form.getByLabel('Confirm password', { exact: true }).fill(owner.password);
    await form.getByRole("button", { name: "Create account" }).click();
    await expect(page.locator("html")).toHaveAttribute("data-signed-in", owner.username);
    await skipProfilePhotos(page, owner.username);
    captions.endStep("Email verification and required signup fields show a clear result.");

    await page.getByRole("button", { name: "Your profile", exact: true }).click();
    await page.getByRole("tab", { name: "About me" }).click();
    const shared = page.getByRole("region", { name: "Shared with people who scan your QR" });
    await shared.getByRole("button", { name: "Add a way to reach you" }).click();
    await shared.getByRole("textbox", { name: "Signal" }).fill("maker.42");
    await shared.getByRole("button", { name: "Save" }).click();
    await expect(shared.getByRole("button", { name: "Copy Signal username maker.42" })).toBeVisible();

    // Read the URL produced by the actual clipboard control without depending on OS permissions.
    await page.evaluate(() => {
      Object.defineProperty(navigator.clipboard, "writeText", {
        value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
      });
    });
    await page.getByRole("button", { name: "Share your profile" }).first().click();
    await page.getByRole("button", { name: "Copy connection link" }).click();
    const url = await page.locator("html").getAttribute("data-last-copied");
    expect(url).toMatch(/^https?:\/\/[^/]+\/connect#c=v[12]\./);
    // The owner shares a profile by QR (the Signal above): the link carries its key.
    expect(url, "the connection link carries the QR-shared profile key").toMatch(/[#&]k=/);
    await guest.route("https://nominatim.openstreetmap.org/**", (route) => route.fulfill({ json: [] }));
    await guest.goto(url!);
    await expect(guest.getByRole("dialog", { name: "Your profile" })).toBeVisible();
    await expect(guest).toHaveURL(/#people$/);
    const qr = page.getByRole("img", { name: "Your SocialHub connection QR code" });
    const oldQr = await qr.getAttribute("src");
    await page.bringToFront();
    // Codes rotate every 60 s (0abee53e, docs/specs/account-free.md): a new one within a slot.
    await expect.poll(async () => !!(await qr.getAttribute("src")) && await qr.getAttribute("src") !== oldQr,
      { timeout: 75_000, message: "the host’s visible QR rotated while the guest waited" }).toBe(true);
    const banner = page.getByRole("region", { name: "Notifications" }).getByRole("button", { name: new RegExp(`${guestNameText} connected with you`) });
    const connected = expect(banner).toBeVisible({ timeout: 45_000 });
    const redeemed = guest.waitForResponse((response) =>
      response.url().endsWith("/connections/code/redeem") && response.ok(), { timeout: 40_000 });
    await acceptProfileSheet(guest, guestNameText);
    await redeemed;
    await connected;
    const where = guest.getByRole("dialog", { name: "Where did you meet?" });
    await expect(where).toBeVisible();
    const locate = where.getByRole("button", { name: "Add where you met" });
    if (await locate.isVisible()) await locate.click();
    const search = where.getByRole("textbox", { name: "Where did you meet?" });
    await search.fill("Daily makerspace");
    await search.press("Enter");
    await expect(where.getByLabel("Selected place")).toContainText("Daily makerspace");
    await where.getByRole("button", { name: "Save and share" }).click();
    await expect(where).toHaveCount(0);
    const profile = guest.getByRole("region", { name: "Profile details" });
    await expect(profile.getByRole("tab", { name: "About me" })).toHaveAttribute("aria-selected", "true");
    const methods = profile.getByRole("region", { name: /^Ways to reach/ });
    // The owner's QR-shared profile is fetched and decrypted after the scan.
    await expect(methods.getByRole("button", { name: "Copy Signal username maker.42" })).toBeVisible({ timeout: 30_000 });
    await expect(guest.getByRole("log", { name: "Messages" })).toHaveCount(0);
    const beforeBio = await methods.evaluate((element) => {
      const bio = element.parentElement?.querySelector(".panel.stack, .refined-about");
      return bio ? Boolean(element.compareDocumentPosition(bio) & Node.DOCUMENT_POSITION_FOLLOWING) : false;
    });
    expect(beforeBio).toBe(true);
    await guest.screenshot({ path: info.outputPath("connection-profile-about.png") });
    captions.endStep("The scan opens the saved profile in People with Signal before the bio.");
    await profile.getByRole("button", { name: "Message", exact: true }).click();

    await guest.locator(".composer-action-toggle").click();
    const attach = guest.getByRole("button", { name: "Add attachment" });
    await attach.click();
    const signup = guest.getByRole("dialog", { name: "SocialHub account" });
    await expect(signup).toContainText("Sign up to send voice messages and files");
    await guest.screenshot({ path: info.outputPath("guest-files-signup.png") });
    await signup.getByRole("button", { name: "Close", exact: true }).click();
    await guest.getByRole("textbox", { name: "Message", exact: true }).fill("Hello from the daily onboarding check");
    await guest.getByRole("button", { name: "Send", exact: true }).click();
    await page.goto("/#chats");
    await page.getByRole("button", { name: `Open conversation with ${guestNameText}` }).click();
    await expect(page.getByRole("log", { name: "Messages" }).getByText("Hello from the daily onboarding check")).toBeVisible();
    const callButton = guest.getByRole("button", { name: `Call ${owner.username}` });
    const calling = guest.waitForResponse((response) =>
      response.url().endsWith("/calls") && response.request().method() === "POST" && response.ok());
    await callButton.click();
    const { id } = await (await calling).json();
    const accept = page.getByRole("button", { name: `Accept call from ${guestNameText}` });
    await expect(accept).toBeVisible();
    const answered = page.waitForResponse((response) =>
      response.url().endsWith("/state") && response.request().method() === "POST" && response.ok());
    await accept.click();
    expect((await (await answered).json()).guest_deadline).toBeTruthy();
    const ended = guest.waitForResponse((response) =>
      response.url().endsWith(`/calls/${id}/state`) && response.request().method() === "POST" && response.ok()
        && response.request().postDataJSON().state === "ended");
    const callDialog = guest.locator(".call-screen");
    await guest.getByRole("button", { name: "End call", exact: true }).click();
    await ended;
    await expect(guest.getByRole("button", { name: "End call", exact: true })).toHaveCount(0);
    const closeCall = callDialog.getByRole("button", { name: "Close", exact: true });
    if (await closeCall.isVisible()) await closeCall.click();

    // Advance the stored duration of this synthetic call inside the isolated E2B stack.
    // Keep the staging and any external database outside this test helper.
    if (process.env.SOCIALHUB_E2B_CALL_BUDGET === "1") {
      expect(id).toMatch(/^[a-zA-Z0-9_-]+$/);
      execFileSync("psql", ["-h", "127.0.0.1", "-p", "5457", "-U", "socialhub", "-d", "socialhub",
        "-v", "ON_ERROR_STOP=1", "-c",
        `UPDATE calls SET answered_at=now()-interval '31 minutes', ended_at=now(),
            guest_deadline=now() WHERE id='${id}'`],
      { env: { ...process.env, PGPASSWORD: "development-only-socialhub" }, stdio: "pipe" });
      // The guest budget is per UTC day (calls.rs `guest_seconds_left` counts from midnight). In
      // the first half hour of a day the 31 minutes reach back into yesterday and can't use it up:
      // then the call must still go through, otherwise it is refused.
      const minutesToday = (Date.now() % 86_400_000) / 60_000;
      const second = guest.waitForResponse((response) =>
        response.url().endsWith("/calls") && response.request().method() === "POST", { timeout: 20_000 })
        .then(async (response) => `${response.status()} ${(await response.text()).slice(0, 120)}`, () => "no call request");
      await callButton.click();
      if (minutesToday >= 32) {
        await expect(guest.getByText(/reached (the|its) daily call limit/).first()).toBeVisible().catch(async (error: Error) => {
          throw new Error(`${error.message}\nThe guest's second call got: ${await second}`);
        });
      } else {
        await expect(accept).toBeVisible();
        await accept.click();
        await guest.getByRole("button", { name: "End call", exact: true }).click();
        await expect(guest.getByRole("button", { name: "End call", exact: true })).toHaveCount(0);
      }
    }
    await guest.screenshot({ path: info.outputPath("guest-chat.png") });
    captions.endStep("The account receives the guest’s message and call. Guest file attachments are disabled.");
    await captions.save();
  } finally {
    await other.close();
  }
});
