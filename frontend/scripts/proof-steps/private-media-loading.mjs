import { expect } from "@playwright/test";

// Private picture and background on their way to this device (Marco, 7 Dec 2026;
// docs/specs/profile-images.md "Own devices"): the loading fill on the own profile and on a
// connection's profile, never the public picture. The two-device flow itself is proven by the
// real-backend spec tests/real/own-private-media.spec.ts.
export default async function steps(page, { caption, checkpoint }) {
  for (const [variant, text] of [
    ["ownPrivateLoading", "Your private picture and background were replaced on another device: loading, not the public ones."],
    ["connectedPrivateLoading", "A connection's newer private picture is on its way: loading, not their public picture."],
  ]) {
    caption(text);
    const url = new URL(`/dev/preview/ProfileHeader?chrome=0&variant=${variant}`, page.url());
    url.searchParams.set("theme", new URL(page.url()).searchParams.get("theme") ?? "light");
    await page.goto(url.href);
    await expect(page.locator('img.portrait[data-loading="private"]')).toBeVisible();
    await expect(page.locator('.header-bg[data-loading="private"]')).toBeVisible();
    await page.waitForTimeout(1600);
    await checkpoint(variant.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`));
  }
}
