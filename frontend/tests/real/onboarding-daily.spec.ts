import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";
import { acceptProfileSheet, account, guestName, mailCode, opened, skipProfilePhotos } from "./backend";
import { proofCaptions } from "./proof";

test("email signup and guest scan open a two-way chat and calls @phone", async ({ page, browser }, info) => {
  test.setTimeout(220_000);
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
    await page.getByRole("button", { name: /^Sign up(?: to sync)?$/ }).click();
    const form = page.getByRole("form", { name: "Sign up" });
    await form.getByLabel("Email", { exact: true }).fill(owner.email);
    const after = Date.now();
    await form.getByRole("button", { name: "Send code" }).click();
    await form.getByLabel("Code from the email").fill(await mailCode(owner.email, after));
    await form.getByRole("button", { name: "Create account" }).click();
    await expect(form.getByRole("alert")).toContainText("Use at least 3 characters");
    await form.getByLabel("Username").fill(owner.username);
    await form.getByLabel("Password", { exact: true }).fill(owner.password);
    await form.getByRole("button", { name: "Create account" }).click();
    await expect(page.locator("html")).toHaveAttribute("data-signed-in", owner.username);
    await skipProfilePhotos(page, owner.username);
    captions.endStep("Email verification and required signup fields show a clear result.");

    // Read the URL produced by the actual clipboard control without depending on OS permissions.
    await page.evaluate(() => {
      Object.defineProperty(navigator.clipboard, "writeText", {
        value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
      });
    });
    await page.getByRole("button", { name: "Share your profile" }).first().click();
    await page.getByRole("button", { name: "Copy connection link" }).click();
    const url = await page.locator("html").getAttribute("data-last-copied");
    expect(url).toMatch(/^https?:\/\/[^/]+\/connect#c=v1\./);
    await guest.route("https://nominatim.openstreetmap.org/**", (route) => route.fulfill({ json: [] }));
    await guest.goto(url!);
    await expect(guest.getByRole("dialog", { name: "Your profile" })).toBeVisible();
    await expect(guest).toHaveURL(/#chats$/);
    const qr = page.getByRole("img", { name: "Your SocialHub connection QR code" });
    const oldQr = await qr.getAttribute("src");
    await page.bringToFront();
    await expect.poll(async () => !!(await qr.getAttribute("src")) && await qr.getAttribute("src") !== oldQr,
      { timeout: 40_000, message: "the host’s visible QR rotated while the guest waited" }).toBe(true);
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
    captions.endStep("A new guest connects after the QR rotates and shares where they met.");

    const attach = guest.getByRole("button", { name: "Attach a file" });
    await expect(attach).toHaveAttribute("aria-disabled", "true");
    await attach.click({ force: true });
    await expect(guest.locator(".attach-hint.shown")).toHaveText("Create a free account to send photos and files");
    await guest.getByRole("textbox", { name: "Message", exact: true }).fill("Hello from the daily onboarding check");
    await guest.getByRole("button", { name: "Send", exact: true }).click();
    await page.goto("/#chats");
    await page.getByRole("button", { name: `Open conversation with ${guestNameText}` }).click();
    await expect(page.getByRole("log", { name: "Messages" }).getByText("Hello from the daily onboarding check")).toBeVisible();
    const callButton = guest.getByRole("button", { name: `Voice call with ${owner.username}` });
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
    await guest.getByRole("button", { name: "End call", exact: true }).click();
    await expect(guest.getByRole("button", { name: "End call", exact: true })).toHaveCount(0);

    // Advance the stored duration of this synthetic call inside the isolated E2B stack.
    // Keep the staging and any external database outside this test helper.
    if (process.env.SOCIALHUB_E2B_CALL_BUDGET === "1") {
      expect(id).toMatch(/^[a-zA-Z0-9_-]+$/);
      execFileSync("psql", ["-h", "127.0.0.1", "-p", "5457", "-U", "socialhub", "-d", "socialhub",
        "-v", "ON_ERROR_STOP=1", "-c",
        `UPDATE calls SET answered_at=now()-interval '31 minutes', ended_at=now(),
            guest_deadline=now() WHERE id='${id}'`],
      { env: { ...process.env, PGPASSWORD: "development-only-socialhub" }, stdio: "pipe" });
      await callButton.click();
      await expect(guest.getByText(/reached the daily call limit/)).toBeVisible();
    }
    await guest.screenshot({ path: info.outputPath("guest-chat.png") });
    captions.endStep("The account receives the guest’s message and call. Guest file attachments are disabled.");
    await captions.save();
  } finally {
    await other.close();
  }
});
