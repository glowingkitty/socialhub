import { expect, test } from "@playwright/test";

test("post tools swap inline and the CTA appears in the design-system accent", async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 750 });
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  const tools = composer.getByRole("group", { name: "Post attachments and audience" });
  const add = tools.getByRole("button", { name: "Add", exact: true });
  const close = tools.getByRole("button", { name: "Close", exact: true });
  const post = tools.getByRole("button", { name: "Post", exact: true });
  const camera = tools.getByRole("button", { name: "Take a photo or video" });
  const microphone = tools.getByRole("button", { name: "Record audio clip" });
  await expect(add).toBeVisible();
  await expect(camera).toBeVisible();
  await expect(microphone).toBeVisible();
  await expect(post).toHaveCount(0);

  await add.click();
  await expect(close).toHaveAttribute("aria-expanded", "true");
  await expect(tools.getByRole("button", { name: "Add attachment" })).toBeVisible();
  await expect(camera).toHaveCount(0);
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await close.click();
  await expect(add).toBeFocused();
  await expect(camera).toBeVisible();

  await composer.getByRole("textbox", { name: "Your post" }).fill("A draft");
  await expect(post).toBeEnabled();
  await expect(camera).toHaveCount(0);
  await expect(microphone).toHaveCount(0);
  expect(await post.evaluate((button) => {
    const swatch = document.createElement("span");
    swatch.style.backgroundColor = "var(--accent)";
    button.append(swatch);
    const matches = getComputedStyle(swatch).backgroundColor === getComputedStyle(button).backgroundColor;
    swatch.remove();
    return matches;
  })).toBe(true);

  await add.click();
  await tools.getByRole("button", { name: "Scheduled posts" }).click();
  const schedule = composer.getByRole("dialog", { name: "Scheduled posts" });
  await expect(schedule).toHaveAttribute("data-detent", "medium");
  await schedule.getByRole("button", { name: "Close", exact: true }).click();
  await add.click();
  await tools.getByRole("button", { name: "Add poll" }).click();
  const poll = composer.getByRole("dialog", { name: "Poll" });
  await expect(poll).toHaveAttribute("data-bottom-sheet", "");
  await expect(schedule).toHaveCount(0);
  await poll.getByRole("button", { name: "Close", exact: true }).click();

  await tools.getByRole("button", { name: /^Audience:/ }).click();
  const audience = page.getByRole("dialog", { name: "Choose audience" });
  await expect(audience).toBeVisible();
  expect(await audience.evaluate((element) => getComputedStyle(element, "::backdrop").backdropFilter)).toContain("blur(");
});
