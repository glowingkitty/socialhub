import assert from "node:assert/strict";

export default async function provePrivacyPolicy(page, { caption, width }) {
  const section = page.getByRole("heading", { name: "Known child sexual abuse material", exact: true });
  const errors = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await page.getByRole("heading", { name: "Privacy Policy", exact: true }).waitFor();
  caption("Open the Privacy Policy.");
  await page.waitForTimeout(1400); // Keep the opening caption readable.
  await section.scrollIntoViewIfNeeded();
  await section.evaluate((heading) => {
    heading.scrollIntoView({ block: "start" });
    window.scrollBy(0, -16);
  });
  const statement = section.locator("xpath=following-sibling::p[1]");
  assert.match(await statement.innerText(), /\[SocialHub\] accesses Shield by Project Arachnid/);
  const scope = section.locator("xpath=following-sibling::p[2]");
  assert.match(await scope.innerText(), /Only those hashes are sent/);
  assert.match(await section.locator("xpath=following-sibling::p[3]").innerText(), /chat messages are never scanned/);
  assert.match(await section.locator("xpath=following-sibling::p[4]").innerText(), /never use match data for AI training/);
  assert.ok(await page.locator("main").evaluate((element) => element.scrollWidth) <= width);
  assert.deepEqual(errors, []);
  caption("Shield receives only hashes of public media.");
  await page.waitForTimeout(2600); // Leave the disclosure on screen for the recording.
}
