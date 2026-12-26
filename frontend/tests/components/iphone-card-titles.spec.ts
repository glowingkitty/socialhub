import { expect, test, type Page } from "@playwright/test";
import { openRefined } from "../refined";

// Two title lines at most on the cards of events, spaces and projects. Safari ignores the line limit
// on a <button>, so this file also runs in WebKit (its name puts it in the iphone-webkit project).
const LONG = "End-to-End Encryption is not the End of the Story: Security and Privacy Issues in Signal, WhatsApp & Co.";
const WORD = "Donaudampfschifffahrtselektrizitätenhauptbetriebswerkbauunterbeamtengesellschaftsversammlung";

async function expectTwoLines(page: Page, title: string) {
  const open = page.getByRole("button", { name: title }).first();
  await expect(open).toHaveAccessibleName(new RegExp(`^View (project )?${title.replaceAll(".", "\\.")}$`));
  const found = await page.locator(".item-card").first().evaluate((card) => {
    const box = (part: string) => card.querySelector(part)!.getBoundingClientRect();
    const text = card.querySelector<HTMLElement>(".item-card-title-text") ?? card.querySelector<HTMLElement>(".item-card-title > button")!;
    return {
      lines: Math.round(text.getBoundingClientRect().height / parseFloat(getComputedStyle(text).lineHeight)),
      shortened: text.scrollHeight > text.clientHeight + 1,
      sideways: text.scrollWidth - text.clientWidth,
      underPicture: box(".item-card-title").top >= box(".item-card-picture").bottom,
      apart: box(".item-card-meta").top >= box(".item-card-title").bottom - 1 && box(".item-card-foot").top >= box(".item-card-meta").bottom - 1,
      inside: box(".item-card-foot").bottom <= card.getBoundingClientRect().bottom,
    };
  });
  expect(found).toEqual({ lines: 2, shortened: true, sideways: 0, underPicture: true, apart: true, inside: true });
}

for (const width of [320, 360, 390, 430]) {
  test(`a long title and a long word stay two lines at ${width} px, also with large text`, async ({ page }) => {
    await page.setViewportSize({ width, height: 844 });
    for (const [name, title] of [["title", LONG], ["word", WORD]]) {
      const props = encodeURIComponent(JSON.stringify({ title, openLabel: `View ${title}` }));
      await openRefined(page, "ItemCard", `long&props=${props}`);
      await expect(page.locator(".item-card")).toBeVisible();
      if (process.env.CARD_SHOTS) await page.screenshot({ path: `${process.env.CARD_SHOTS}/${test.info().project.name}-${width}-${name}.png` });
      await expectTwoLines(page, title);
      for (const size of ["150%", "200%"]) {
        await page.evaluate((size) => { document.documentElement.style.fontSize = size; }, size);
        if (process.env.CARD_SHOTS) await page.screenshot({ path: `${process.env.CARD_SHOTS}/${test.info().project.name}-${width}-${name}-${parseInt(size)}.png` });
        await expectTwoLines(page, title);
      }
    }
  });
}

test("events, spaces and projects shorten the same way", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  for (const [component, variant] of [["GatheringCard", "longEvent"], ["GatheringCard", "longSpace"], ["ProjectCard", "long"]]) {
    await openRefined(page, component, variant);
    if (process.env.CARD_SHOTS) await page.screenshot({ path: `${process.env.CARD_SHOTS}/${test.info().project.name}-${variant}.png` });
    await expectTwoLines(page, LONG);
  }
});
