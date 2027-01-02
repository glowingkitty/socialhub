import { expect, test } from "@playwright/test";
import { inNewLook } from "../refined";

// The bar's icons were masks from separate files served with no-store. Safari's engine asked for them
// again after a tap and again for a picture of the page, and such pictures lacked the chosen tab's
// icon. They are part of the page now: here no icon file arrives at all.
const bars = { refined: ["Home", "People", "Events", "Spaces", "Chats"], current: ["People", "Posts", "Events", "Spaces", "Chats"] };

for (const [design, tabs] of Object.entries(bars)) for (const tapped of tabs) {
  test(`all five icons show after a tap on ${tapped} (${design} design)`, async ({ page }) => {
    const asked: string[] = [];
    await page.route(/\/figma\/people-img(Fluent|Famicons|Boxicons|ElMap|BiChat)/, (route) => {
      asked.push(route.request().url());
      return route.abort();
    });
    await page.goto(`/?design=${design}#${tapped === "People" ? "chats" : "people"}`);
    expect(await inNewLook(page)).toBe(design === "refined");
    const nav = page.getByRole("navigation", { name: "Main navigation" });
    const link = (name: string) => nav.getByRole("link", { name, exact: true });
    await expect(link(tapped)).toBeVisible();
    await link(tapped).click();
    await expect(link(tapped)).toHaveAttribute("aria-current", "page");
    const boxes = await Promise.all(tabs.map((name) => link(name).locator(".icon").evaluate((icon) => {
      const { x, y, width, height } = icon.getBoundingClientRect();
      return { x, y, width, height };
    })));
    const picture = (await page.screenshot()).toString("base64");
    const ink = await page.evaluate(async ({ picture, boxes }) => {
      const image = new Image();
      image.src = `data:image/png;base64,${picture}`;
      await image.decode();
      const canvas = document.createElement("canvas");
      canvas.width = image.naturalWidth;
      canvas.height = image.naturalHeight;
      const context = canvas.getContext("2d")!;
      context.drawImage(image, 0, 0);
      const scale = image.naturalWidth / innerWidth;
      return boxes.map(({ x, y, width, height }) => {
        const { data } = context.getImageData(x * scale, y * scale, width * scale, height * scale);
        let drawn = 0;
        for (let i = 0; i < data.length; i += 4)
          if (Math.abs(data[i] - data[0]) + Math.abs(data[i + 1] - data[1]) + Math.abs(data[i + 2] - data[2]) > 90) drawn++;
        return drawn / (data.length / 4);
      });
    }, { picture, boxes });
    tabs.forEach((name, index) => expect(ink[index], `the ${name} icon is drawn`).toBeGreaterThan(0.2));
    expect(asked, "no icon of the bar is a separate file").toEqual([]);
  });
}
