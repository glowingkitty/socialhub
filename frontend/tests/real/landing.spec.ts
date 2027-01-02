import { expect, test } from "@playwright/test";

test("a visitor sees the start page, How it works, one privacy window and Sign up @phone", async ({ page }, info) => {
  await page.goto("/#people");
  const landing = page.locator(".landing");
  await expect(landing.getByRole("heading", { name: "Stay in touch with the people you meet" })).toBeVisible();
  await expect(landing.getByRole("link", { name: "Try beta" })).toHaveAttribute("href", /testflight\.apple\.com\/join\//);
  await expect.poll(() => landing.locator("img").evaluateAll((images) => images.every((image) => (image as HTMLImageElement).naturalWidth > 0))).toBe(true);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  // Share stands beside "Log in" and must not cover the name.
  const name = await landing.getByRole("heading", { name: "SocialHub" }).evaluate((element) => {
    const range = document.createRange(); range.selectNodeContents(element); return range.getBoundingClientRect().right;
  });
  expect((await page.locator(".app-header").getByRole("button", { name: "Share your profile" }).boundingBox())!.x).toBeGreaterThan(name + 8);
  await page.screenshot({ path: info.outputPath("landing.png") });
  const size = page.viewportSize()!;
  if (size.width < 700) {
    // In a phone browser with its bars open, nothing floats over the two buttons.
    await page.setViewportSize({ width: 390, height: 664 });
    for (const button of [landing.getByRole("button", { name: "Sign up", exact: true }), landing.getByRole("link", { name: "How it works" })])
      await expect.poll(() => button.evaluate((element) => {
        const box = element.getBoundingClientRect();
        return [.15, .5, .85].every((part) => element.contains(document.elementFromPoint(box.left + box.width * part, box.bottom - 3)));
      })).toBe(true);
    await page.screenshot({ path: info.outputPath("landing-browser.png") });
    await page.setViewportSize(size);
  }
  if (size.width > 900) {
    await page.setViewportSize({ width: 820, height: 1180 });
    await page.screenshot({ path: info.outputPath("landing-ipad.png") });
    await page.setViewportSize(size);
  }

  await landing.getByRole("link", { name: "How it works" }).click();
  const how = page.getByRole("dialog", { name: "How it works" });
  await expect(how.locator("article h2")).toHaveText(["Meet and connect", "Remember where you met", "Chat and call", "Find events", "Discover community spaces", "Share posts", "Start projects"]);
  await page.screenshot({ path: info.outputPath("how-it-works.png") });
  await how.locator("[data-topic=chat]").getByRole("button", { name: "What stays private" }).click();
  const window = page.getByRole("dialog", { name: "Chats and calls stay between you" });
  await expect(window.getByText("Only the people in a chat can read, see or hear it. Calls too.")).toBeVisible();
  await expect(window.getByRole("link", { name: "Privacy policy" })).toHaveAttribute("href", "/legal/privacy");
  await page.screenshot({ path: info.outputPath("privacy-window.png") });
  await window.getByRole("button", { name: "Close" }).click();
  await expect(window).toHaveCount(0);
  await expect(how).toBeVisible();

  await how.getByRole("button", { name: "Sign up", exact: true }).click();
  await expect(how).toHaveCount(0);
  await expect(page.getByRole("dialog", { name: "SocialHub account" }).getByRole("form", { name: "Sign up" })).toBeVisible();
});

test("the site opens on Home: a visitor can start, sign up or log in there @phone", async ({ page }) => {
  await page.goto("/");
  await expect(page.locator(".section-stack")).toHaveAttribute("data-section", "home");
  await expect(page.locator(".landing").getByRole("button", { name: "Start now" })).toBeVisible();
  const account = page.getByRole("dialog", { name: "SocialHub account" });
  await page.getByRole("button", { name: "Sign up", exact: true }).click();
  await expect(account.getByRole("form", { name: "Sign up" })).toBeVisible();
  await account.getByRole("button", { name: "Close" }).click();
  await page.locator(".app-header").getByRole("button", { name: "Log in", exact: true }).click();
  await expect(account.getByRole("form", { name: "Log in" })).toBeVisible();
});
