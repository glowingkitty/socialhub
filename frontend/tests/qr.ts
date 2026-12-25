import { expect, type Page } from "@playwright/test";

/** What a phone reads from the code on "Share my profile", decoded with the app's own reader. */
export async function readShareCode(page: Page) {
  await expect(page.locator("img.qr")).toBeVisible();
  // A string: Playwright would rewrite the import in a function.
  return page.evaluate<string | null>(`(async () => {
    const { decodeImageFile } = await import("/src/lib/qr-scanner.ts");
    const blob = await (await fetch(document.querySelector("img.qr").src)).blob();
    return decodeImageFile(new File([blob], "code.png", { type: blob.type }));
  })()`);
}
