import { expect, test, type Page } from "@playwright/test";

// The refined post box on the Posts page: the draft, the cursor and the page around it.
async function open(page: Page) {
  await page.goto("/?design=refined#posts");
  const box = page.getByRole("form", { name: "Create a post" });
  const field = box.getByRole("textbox", { name: "Your post" });
  await field.click();
  await expect(box).toHaveAttribute("data-expanded", "true");
  return { box, field };
}

test("the cursor is back in the text after every sheet, and the whole text stays", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill(Array.from({ length: 8 }, (_, i) => `The motorized ballpit, line ${i + 1}`).join("\n"));
  const height = (await field.boundingBox())!.height;
  expect(height).toBeGreaterThan(8 * 20);
  const back = async () => {
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(field).toBeFocused();
    expect((await field.boundingBox())!.height).toBeGreaterThanOrEqual(height - 1);
  };
  await box.getByRole("button", { name: "Close friends" }).click();
  await expect(box.getByRole("button", { name: "Close friends" })).toHaveAttribute("aria-pressed", "true");
  await back();
  await box.getByRole("button", { name: "Add location" }).click();
  await page.getByRole("dialog", { name: "Add a place" }).getByRole("button", { name: "Close" }).click();
  await back();
  await box.getByRole("button", { name: "Add to your post" }).click();
  await page.getByRole("button", { name: "Later" }).click();
  await page.getByRole("dialog", { name: "Post later" }).getByRole("button", { name: "Tomorrow" }).click();
  await page.getByRole("button", { name: "Set time" }).click();
  await back();
});

test("the × and a press outside close the box and keep the draft", async ({ page }) => {
  const { box, field } = await open(page);
  await field.pressSequentially("A draft that stays");
  await box.getByRole("button", { name: "Close, keep as draft" }).click();
  await expect(box).not.toHaveAttribute("data-expanded", "true");
  await expect(field).not.toBeFocused();
  await expect(field).toHaveValue("A draft that stays");
  await field.click();
  await expect(box).toHaveAttribute("data-expanded", "true");
  await page.locator("#main-content article").first().locator("p").first().click();
  await expect(box).not.toHaveAttribute("data-expanded", "true");
  await expect(field).toHaveValue("A draft that stays");
});

test("press and hold on Post opens Post later; the scheduled post then waits under Upcoming", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill("Goes out tomorrow");
  const post = box.getByRole("button", { name: "Post", exact: true });
  const at = (await post.boundingBox())!;
  await page.mouse.move(at.x + at.width / 2, at.y + at.height / 2);
  await page.mouse.down();
  const sheet = page.getByRole("dialog", { name: "Post later" });
  await expect(sheet).toBeVisible();
  await page.mouse.up();
  await sheet.getByRole("button", { name: "Tomorrow" }).click();
  await sheet.getByRole("button", { name: "Set time" }).click();
  await box.getByRole("button", { name: "Schedule", exact: true }).click();
  await expect(field).toHaveValue("");
  await box.getByRole("button", { name: "Add to your post" }).click();
  await page.getByRole("button", { name: "Later" }).click();
  await sheet.getByRole("button", { name: "Tomorrow" }).click();
  // The waiting post is listed, and the same minute is pointed out without blocking anything.
  await expect(sheet.locator("[data-schedule]")).toContainText("Goes out tomorrow");
  await expect(sheet.locator("[data-collision=same]")).toContainText("Goes out tomorrow");
  await expect(sheet.getByRole("button", { name: "Set time" })).toBeEnabled();
});

test("nothing floats over the text while writing, and the controls come back", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill(Array.from({ length: 30 }, (_, i) => `line ${i}`).join("\n"));
  const covering = () => field.evaluate((element) => {
    const a = element.getBoundingClientRect();
    return Array.from(document.querySelectorAll<HTMLElement>(".app-header button, .app-header a, .app-shell > button")).filter((item) => {
      const b = item.getBoundingClientRect();
      return getComputedStyle(item).visibility !== "hidden" && b.width > 0 && b.height > 0 && b.left < a.right && b.right > a.left && b.top < a.bottom && b.bottom > a.top;
    }).map((item) => item.getAttribute("aria-label") ?? item.className);
  });
  for (const top of [0, 60, 160]) {
    await box.evaluate((element, y) => {
      let scroller = element.parentElement;
      while (scroller && !(scroller.scrollHeight > scroller.clientHeight + 1 && /auto|scroll/.test(getComputedStyle(scroller).overflowY))) scroller = scroller.parentElement;
      (scroller ?? document.scrollingElement)!.scrollTop = y;
    }, top);
    await expect(field).toBeFocused();
    await expect.poll(covering).toEqual([]);
  }
  await field.fill("");
  await field.blur();
  await expect(page.locator(".app-header .my-profile")).toBeVisible();
});

test("Escape in a sheet closes only that sheet", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill("Still here");
  await box.getByRole("button", { name: "Add to your post" }).click();
  const sheet = page.getByRole("dialog", { name: "Add to your post" });
  await expect(sheet).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(sheet).toHaveCount(0);
  await expect(box).toHaveAttribute("data-expanded", "true");
  await expect(field).toHaveValue("Still here");
});
