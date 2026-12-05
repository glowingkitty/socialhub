// Proof steps: cross-posting through Buffer (docs/specs/crossposting.md) in the bare previews
// with the synthetic stand-in for the core (crosspost-preview.ts): Settings → Buffer (a wrong key,
// then a right one, a default channel), the composer's "Also post to…" picker with the platform
// limits, and the own post's results with Retry.
export default async function crosspost(page, { width }) {
  const pause = (ms) => page.waitForTimeout(ms);
  const open = async (path) => {
    await page.goto(new URL(`${path}${path.includes("?") ? "&" : "?"}chrome=0&width=${width}`, page.url()).href);
    await page.locator('[data-preview-ready="true"]').waitFor({ state: "attached" });
    await pause(700);
  };
  await open("/dev/preview/BufferSettings");
  const key = page.getByLabel("Buffer API key");
  await key.click();
  await key.pressSequentially("bad-key-1234", { delay: 40 });
  await page.getByRole("button", { name: "Connect" }).click();
  await pause(1200);
  await key.fill("");
  await key.pressSequentially("buf_example_key_9b2c", { delay: 30 });
  await page.getByRole("button", { name: "Connect" }).click();
  await page.locator('[data-state="connected"]').waitFor();
  await pause(900);
  await page.getByRole("checkbox", { name: /Ada on Mastodon/ }).check();
  await pause(600);
  await page.getByRole("checkbox", { name: /ada\.example\.org/ }).check();
  await pause(1200);
  await open("/dev/preview/PostComposer?variant=crosspostPicker");
  await pause(1200);
  await page.getByRole("group", { name: "Also post to" }).getByRole("checkbox", { name: /Ada Example/ }).check();
  await pause(800);
  await page.getByRole("radio", { name: "Add to queue" }).click();
  await pause(800);
  await page.getByRole("button", { name: "Done" }).click();
  await pause(1400);
  await open("/dev/preview/PostComposer?variant=crosspostPrivate");
  await page.getByLabel("Your post").focus();
  await pause(1400);
  await open("/dev/preview/CrosspostStatus");
  await pause(900);
  await page.getByRole("button", { name: /^Retry LinkedIn/ }).click();
  await pause(1500);
}
