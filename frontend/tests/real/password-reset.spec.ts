import { expect, test } from "@playwright/test";
import { openSettings } from "../settings";
import { account, enrollAuthenticator, mailCode, openGuestLogin, opened, signUp, signedIn } from "./backend";

for (const totp of [false, true]) {
  test(`email and a one-time backup code reset a password ${totp ? "with" : "without"} TOTP @phone`, async ({ browser, page }, info) => {
    const owner = await browser.newPage();
    const a = account(totp ? "reset-totp" : "reset");
    await signUp(owner, a);
    if (totp) await enrollAuthenticator(owner);

    const security = await openSettings(owner, "Security");
    await security.getByTestId("security-backup-codes").click();
    await owner.getByRole("dialog", { name: "Backup codes" }).getByRole("button", { name: "Generate backup codes" }).click();
    const saved = owner.getByRole("dialog", { name: "Save your backup codes" });
    await expect(saved.locator("code")).toHaveCount(5);
    const backupCode = (await saved.locator("code").first().textContent())!;
    await saved.getByRole("button", { name: "Done" }).click();
    await expect(saved).toHaveCount(0);

    const recover = async (page: typeof owner) => {
      await page.goto("/#people");
      await opened(page);
      await openGuestLogin(page);
      await page.getByText(/forgot.*password/i).click();
      const form = page.getByRole("form", { name: "Recover your account" });
      await form.getByLabel("Email", { exact: true }).fill(a.email);
      const after = Date.now();
      await form.getByRole("button", { name: "Send code", exact: true }).click();
      await form.getByLabel("Code from the email").fill(await mailCode(a.email, after));
      await form.getByLabel("New password", { exact: true }).fill("a newly recovered password 2026");
      await form.getByLabel("Confirm password").fill("a newly recovered password 2026");
      return form;
    };

    const reset = page;
    const form = await recover(reset);
    const submit = form.getByRole("button", { name: "Recover account", exact: true });
    await expect(submit).toBeDisabled();
    await form.getByLabel("Recovery key or backup code").fill(backupCode);
    await submit.click();
    await signedIn(reset, a);
    const updated = await openSettings(reset, "Security");
    const remaining = updated.getByText("Unused codes: 4");
    await expect(remaining).toBeVisible();
    if (process.env.SOCIALHUB_EXPORT_PROOF === "1") {
      await remaining.scrollIntoViewIfNeeded();
      await reset.screenshot({ path: info.outputPath("backup-code-used.png") });
    }

    const replay = await browser.newPage();
    const replayForm = await recover(replay);
    await replayForm.getByLabel("Recovery key or backup code").fill(backupCode);
    await replayForm.getByRole("button", { name: "Recover account", exact: true }).click();
    await expect(replayForm.getByRole("alert")).toHaveText("That backup code is invalid or has already been used.");
  });
}
