import { expect, test, type Locator } from "@playwright/test";

async function checkSurface(surface: Locator, field: Locator, circle: Locator, dark: boolean) {
  await expect(surface).toBeVisible();
  const swatch = await surface.evaluate((element, theme) => {
    const probe = document.createElement("span");
    probe.style.color = `var(${theme ? "--surface-strong" : "--surface"})`;
    probe.style.backgroundColor = "var(--focus-ring)";
    element.parentElement!.append(probe);
    const style = getComputedStyle(probe);
    const result = { fill: style.color, focus: style.backgroundColor };
    probe.remove();
    return result;
  }, dark);
  await expect(surface).toHaveCSS("background-color", swatch.fill);
  const shadow = await circle.evaluate((button) => getComputedStyle(button).boxShadow);
  expect(shadow).not.toBe("none");
  await expect(surface).toHaveCSS("box-shadow", shadow);
  await expect(surface).toHaveCSS("outline-style", "none");

  await field.click();
  await expect(field).toBeFocused();
  await expect(surface).toHaveCSS("outline-color", swatch.focus);
  await expect(surface).toHaveCSS("outline-width", "2px");
  await field.fill("A brighter place to type.");
  await expect(field).toHaveValue("A brighter place to type.");
  await field.blur();
  await expect(surface).toHaveCSS("outline-style", "none");
}

for (const theme of ["light", "dark"] as const) {
  test(`chat and post inputs use a raised, focusable surface in ${theme} mode`, async ({ page }) => {
    await page.emulateMedia({ colorScheme: theme });
    await page.goto(`/?theme=${theme}#chats`);
    await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
    const chat = page.locator(".composer-wrap");
    const width = await chat.evaluate((element) => {
      const bounds = element.getBoundingClientRect();
      const pane = element.parentElement!.getBoundingClientRect();
      return { composer: bounds.width, pane: pane.width, center: (bounds.left + bounds.right - pane.left - pane.right) / 2 };
    });
    expect(width.composer).toBeCloseTo(Math.min(width.pane, 720), 0);
    expect(width.center).toBeCloseTo(0, 0);
    await checkSurface(chat.locator(".input-wrap"), chat.getByRole("textbox", { name: "Message", exact: true }),
      chat.getByRole("button", { name: "Add", exact: true }), theme === "dark");

    await page.goto(`/?theme=${theme}#posts`);
    const post = page.getByRole("form", { name: "Create a post" });
    const field = post.getByRole("textbox", { name: "Your post" });
    expect((await post.boundingBox())!.width).toBeLessThanOrEqual(720);
    const card = await post.evaluate((element) => getComputedStyle(element).backgroundColor);
    await expect(field).not.toHaveCSS("background-color", card);
    await checkSurface(field, field, post.getByRole("button", { name: "Add", exact: true }), theme === "dark");
  });
}
