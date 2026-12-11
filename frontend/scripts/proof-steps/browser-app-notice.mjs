export default async function (page, { checkpoint, caption }) {
  const preview = new URL("/dev/preview/BrowserAppNotice?chrome=0", page.url());
  await page.goto(preview.href + "&variant=install");
  const install = page.getByRole("region", { name: "Install SocialHub" });
  await install.waitFor();
  caption("The install notice offers Install and Later.");
  await install.getByRole("button", { name: "Later" }).focus();
  await page.keyboard.press("Tab");
  await install.getByRole("button", { name: "Install" }).click();
  await checkpoint("install");
  // Hold each state long enough to read its copy in the recording.
  await page.waitForTimeout(1400);

  await page.goto(preview.href);
  const update = page.getByRole("region", { name: "SocialHub update" });
  await update.waitFor();
  caption("The update notice offers Reload and Later.");
  await update.getByRole("button", { name: "Later" }).focus();
  await page.keyboard.press("Tab");
  await update.getByRole("button", { name: "Reload" }).click();
  await checkpoint("update");
  await page.waitForTimeout(1400);
}
