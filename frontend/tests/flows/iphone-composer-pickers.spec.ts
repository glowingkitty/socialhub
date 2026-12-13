import { expect, test } from "@playwright/test";

for (const section of ["chats", "posts"] as const) {
  test(`${section} opens one system attachment chooser from its icon`, async ({ page }) => {
    await page.goto(`/#${section}`);
    if (section === "chats") {
      await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
    }
    const composer = page.locator(section === "chats" ? ".composer-wrap" : "[data-post-composer]");
    const toggle = composer.locator(".composer-action-toggle");
    await toggle.click();
    const attach = composer.getByRole("button", { name: "Add attachment", exact: true });
    await expect(attach.locator(".icon")).toHaveCount(1);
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
