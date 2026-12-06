// Proof steps: Settings → Buffer key field (docs/specs/crossposting.md "Connecting"): typing keeps
// focus, "Paste from clipboard" fills in a cleaned key (quotes and a line break removed), a sentence
// instead of a key is caught before sending, then Connect. The clipboard is a synthetic stand-in.
export default async function bufferPaste(page, { width }) {
  const pause = (ms) => page.waitForTimeout(ms);
  const clipboard = (text) => page.evaluate((value) => {
    Object.defineProperty(navigator, "clipboard", { configurable: true, value: { readText: async () => value } });
  }, text);
  await page.goto(new URL(`/dev/preview/BufferSettings?chrome=0&width=${width}`, page.url()).href);
  await page.locator('[data-preview-ready="true"]').waitFor({ state: "attached" });
  await pause(800);
  const key = page.getByLabel("Buffer API key");
  await key.click();
  await key.pressSequentially("buf_typed", { delay: 60 });
  await pause(700);
  await key.fill("");
  await clipboard("my key is buf_example_key_9b2c");
  await page.getByRole("button", { name: "Paste from clipboard" }).click();
  await pause(1600);
  await clipboard('  "buf_example_key_9b2c"\n');
  await page.getByRole("button", { name: "Paste from clipboard" }).click();
  await pause(1200);
  await page.getByRole("button", { name: "Connect" }).click();
  await page.locator('[data-state="connected"]').waitFor();
  await pause(1400);
}
