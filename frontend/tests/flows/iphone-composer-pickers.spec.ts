import { addToPost, isRefined } from "../post-composer";
import { expect, test } from "@playwright/test";

for (const section of ["chats", "posts"] as const) {
  test(`${section} opens one system attachment chooser from its icon`, async ({ page }) => {
    await page.goto(`/#${section}`);
    if (section === "chats") {
      await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
    }
    const composer = page.locator(section === "chats" ? ".composer-wrap" : "[data-post-composer]");
    if (section === "posts" && await isRefined(page)) {
      // The refined post box has photos and files as tiles of one sheet, on one system chooser.
      await expect(composer.locator('input[type="file"]:not([capture])')).toHaveCount(1);
      for (const [tile, kinds] of [["Photo", ["image/", "video/"]], ["File", [".pdf", ".svg"]]] as const) {
        const chooser = page.waitForEvent("filechooser");
        await addToPost(composer, tile);
        const input = (await chooser).element();
        for (const kind of kinds) expect(await input.getAttribute("accept")).toContain(kind);
        expect(await input.getAttribute("capture")).toBeNull();
        await expect(page.getByRole("dialog")).toHaveCount(0);
      }
      return;
    }
    const toggle = composer.locator(".composer-action-toggle");
    await toggle.click();
    const attach = composer.getByRole("button", { name: "Add attachment", exact: true });
    await expect(attach.locator(".icon, svg")).toHaveCount(1);
    await expect(composer.locator('input[type="file"]:not([capture])')).toHaveCount(1);
    await expect(composer.getByRole("button", { name: /^(Photos|File)$/ })).toHaveCount(0);

    const chooser = page.waitForEvent("filechooser");
    await attach.click();
    const input = (await chooser).element();
    const accept = await input.getAttribute("accept");
    if (section === "posts") {
      for (const kind of ["image/", "video/", ".pdf", ".svg"]) expect(accept).toContain(kind);
    } else {
      expect(accept).toBeNull();
    }
    expect(await input.getAttribute("capture")).toBeNull();
    await expect(toggle).toHaveAttribute("aria-expanded", "false");
    await expect(page.getByRole("dialog")).toHaveCount(0);
  });
}
