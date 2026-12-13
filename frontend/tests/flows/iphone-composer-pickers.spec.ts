import { expect, test } from "@playwright/test";

for (const section of ["chats", "posts"] as const) {
  test(`${section} opens the photo and file pickers directly`, async ({ page }) => {
    await page.goto(`/#${section}`);
    if (section === "chats") {
      await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
    }
    const composer = page.locator(section === "chats" ? ".composer-wrap" : "[data-post-composer]");
    const toggle = composer.locator(".composer-action-toggle");

    await toggle.click();
    const photos = composer.getByRole("button", { name: "Photos", exact: true });
    const file = composer.getByRole("button", { name: "File", exact: true });
    await expect(photos.locator("svg")).toHaveCount(1);
    await expect(file.locator(".icon")).toHaveCount(1);
    const photoChooser = page.waitForEvent("filechooser");
    await photos.click();
    const photoInput = (await photoChooser).element();
    const acceptedPhotos = await photoInput.getAttribute("accept");
    expect(acceptedPhotos).toContain("image/");
    expect(acceptedPhotos).toContain("video/");
    expect(acceptedPhotos).not.toContain(".pdf");
    expect(await photoInput.getAttribute("capture")).toBeNull();
    await expect(toggle).toHaveAttribute("aria-expanded", "false");

    await toggle.click();
    const fileChooser = page.waitForEvent("filechooser");
    await file.click();
    const fileInput = (await fileChooser).element();
    expect(await fileInput.getAttribute("accept")).toEqual(section === "posts"
      ? expect.stringContaining(".pdf") : null);
    await expect(toggle).toHaveAttribute("aria-expanded", "false");
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(file).toHaveCount(0);
  });
}
