import { expect, test } from "../refined";

// With large text the labels of the bottom bar and of an opened page's sections stay whole and apart.
for (const language of ["en", "de"]) for (const [name, width, height] of [["small phone", 320, 568], ["phone", 390, 664], ["iPad", 820, 1180], ["laptop", 1440, 900]] as const)
  test(`${name}, ${language}: labels stay whole and apart at every text size`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    if (language === "de") await page.addInitScript(() => localStorage.setItem("socialhub-language", "de"));
    await page.goto("/?panel=profile:lena&person=lena#people");
    await expect(page.locator("#context-pane .profile-sections-bar")).toBeVisible();
    for (const size of [100, 130, 160, 200]) {
      await page.evaluate((percent) => { document.documentElement.style.setProperty("font-size", `${percent}%`, "important"); }, size);
      await page.waitForTimeout(300);
      const seen = await page.evaluate(() => {
        const text = (node: Element) => { const range = document.createRange(); range.selectNodeContents(node); return range.getBoundingClientRect(); };
        const labels = [...document.querySelectorAll('.nav-position a span')].filter((node) => node.textContent?.trim()).map(text);
        const nav = document.querySelector(".nav-position .bottom-nav")!.getBoundingClientRect();
        const bar = document.querySelector("#context-pane .profile-sections-bar")!.getBoundingClientRect();
        const titles = [...document.querySelectorAll("#context-pane .profile-section-title")].map((node) => ({ text: text(node), box: node.getBoundingClientRect(), font: parseFloat(getComputedStyle(node).fontSize) }));
        return {
          labels: labels.length, label: parseFloat(getComputedStyle([...document.querySelectorAll(".nav-position a span")].find((node) => node.textContent?.trim())!).fontSize),
          apart: labels.every((box, index) => !index || box.left >= labels[index - 1].right + 1),
          inBar: labels.every((box) => box.left >= nav.left && box.right <= nav.right && box.bottom <= nav.bottom + .5),
          titles: titles.every(({ text, box, font }) => box.height >= font && text.top >= bar.top - 2 && box.bottom <= bar.bottom),
          bar: bar.height, overflow: document.documentElement.scrollWidth - document.documentElement.clientWidth,
        };
      });
      expect(seen, `${size} %`).toMatchObject({ labels: 5, apart: true, inBar: true, titles: true, overflow: 0 });
      if (size === 100) expect(seen, "as designed at the usual size").toMatchObject({ label: 12, bar: 80 });
      else expect(seen.label, "never smaller than usual").toBeGreaterThanOrEqual(12);
      if (process.env.SHOTS && size !== 160) await page.screenshot({ path: `${process.env.SHOTS}/large-${test.info().project.name}-${name}-${language}-${size}.png` });
    }
  });
