import type { BrowserContext } from "@playwright/test";

/** Synthetic social profile used by the local OCR proof. The screenshot has no network assets. */
export async function syntheticProfile(context: BrowserContext) {
  const page = await context.newPage();
  await page.setViewportSize({ width: 390, height: 844 });
  try {
    await page.setContent(`<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
      <body style="font: 24px sans-serif; margin: 24px; color: #141414; background: white">
        <b>@juniper.vale</b>
        <div style="width: 84px; height: 84px; margin: 26px 0 16px; border-radius: 50%; display: grid;
          place-items: center; background: #e8eee1; color: #233b20; font-size: 32px">JV</div>
        <strong>Juniper Vale</strong>
        <p style="font-size: 17px">Local printmaker</p>
      </body>`);
    return await page.screenshot({ scale: "css" });
  } finally {
    await page.close();
  }
}
