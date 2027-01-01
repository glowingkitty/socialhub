import { expect, test, type Page } from "@playwright/test";

const open = async (page: Page, component: string, query = "") => {
  await page.goto(`/dev/preview/${component}?chrome=0${query}`);
  await expect(page.locator(`[data-component="${component}"]`).first()).toBeVisible();
  await page.evaluate(() => document.addEventListener("preview-action", (event) => ((window as unknown as { last: string }).last = (event as CustomEvent).detail)));
};
const last = (page: Page) => page.evaluate(() => (window as unknown as { last?: string }).last);

test("an animal is offered, and the next four can be shown", async ({ page }) => {
  await open(page, "DrawnPicturePicker");
  await expect(page.getByRole("heading", { name: "You’re the owl" })).toBeVisible();
  await expect(page.getByText("Lena sees this instead of your face.")).toBeVisible();
  const four = page.getByTestId("drawn-four").getByRole("button");
  await expect(four).toHaveCount(4);
  await four.nth(1).click();
  await expect(page.getByRole("heading", { name: "You’re the snail" })).toBeVisible();
  await expect(page.getByTestId("drawn-picture")).toHaveAttribute("alt", "A snail");
  const before = await four.evaluateAll((all) => all.map((one) => one.getAttribute("aria-label")));
  await page.getByRole("button", { name: "Show others" }).click();
  const after = await four.evaluateAll((all) => all.map((one) => one.getAttribute("aria-label")));
  expect(after.filter((name) => before.includes(name))).toEqual([]);
  await page.getByRole("button", { name: "Use the snail" }).click();
  expect(await last(page)).toBe('use:{"thing":"snail","background":"forest"}');
});

test("no person is chosen until someone taps one", async ({ page }) => {
  await open(page, "DrawnPicturePicker");
  await page.getByRole("button", { name: "People", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Choose a person" })).toBeVisible();
  await expect(page.getByText("It doesn’t have to look like you.")).toBeVisible();
  await expect(page.getByTestId("drawn-four").locator('[aria-pressed="true"]')).toHaveCount(0);
  await expect(page.getByTestId("drawn-use")).toBeDisabled();
  await expect(page.getByRole("button", { name: "Change it" })).toBeDisabled();
  await page.getByRole("button", { name: "Person with curls and freckles, hair colour: red" }).click();
  await expect(page.getByRole("heading", { name: "You chose this one" })).toBeVisible();
  await expect(page.getByText("It doesn’t have to look like you.")).toBeVisible();
  await expect(page.getByTestId("drawn-use")).toBeEnabled();
});

test("a person can be changed with the keyboard", async ({ page }) => {
  await open(page, "DrawnPicturePicker", "&variant=person");
  await page.getByRole("button", { name: "Change it" }).click();
  await expect(page.getByRole("heading", { name: "Make it yours" })).toBeFocused();
  const hair = page.getByRole("radiogroup", { name: "Hair colour" });
  await hair.getByRole("radio", { name: "red" }).press("ArrowRight");
  await expect(hair.getByRole("radio", { name: "blond" })).toBeFocused();
  await expect(hair.getByRole("radio", { name: "blond" })).toBeChecked();
  await page.getByRole("button", { name: "glasses", exact: true }).click();
  await expect(page.getByTestId("drawn-picture")).toHaveAttribute("alt", "Person with curls, glasses, and freckles, hair colour: blond");
  await page.getByTestId("drawn-done").click();
  await expect(page.getByRole("button", { name: "Change it" })).toBeFocused();
  await page.getByTestId("drawn-use").click();
  expect(await last(page)).toContain('"hair":"blond"');
});

test("with Lockdown mode on, nothing says it will be turned on", async ({ page }) => {
  await open(page, "DrawnPicturePicker", "&variant=profile");
  await expect(page.getByText("This turns on Lockdown mode")).toHaveCount(0);
  await expect(page.getByText("People you meet see this instead of your face.")).toBeVisible();
  await expect(page.getByRole("heading", { name: "You’re the fox" })).toBeVisible();
});

for (const [name, width, height] of [["phone", 390, 900], ["narrow", 320, 700], ["tablet", 820, 1180], ["laptop", 1440, 900]] as const)
  test(`fits on ${name}, light and dark, English and German`, async ({ page }, info) => {
    await page.setViewportSize({ width, height });
    for (const [component, variant] of [["DrawnPicturePicker", ""], ["DrawnPicturePicker", "person"], ["DrawnPersonEditor", ""]])
      for (const theme of ["light", "dark"])
        for (const lang of ["en", "de"]) {
          await page.addInitScript((value) => localStorage.setItem("socialhub-language", value), lang);
          await open(page, component, `&theme=${theme}${variant ? `&variant=${variant}` : ""}`);
          const wide = await page.evaluate(() => document.documentElement.scrollWidth - innerWidth);
          expect(wide, `${component} ${theme} ${lang}`).toBeLessThanOrEqual(0);
          const clipped = await page.locator(".drawn-picker button").evaluateAll((all) => all.filter((one) => one.textContent && one.scrollWidth > one.clientWidth + 1).map((one) => one.textContent));
          expect(clipped, `${component} ${theme} ${lang}`).toEqual([]);
          await page.screenshot({ path: info.outputPath(`${component}-${variant || "default"}-${name}-${theme}-${lang}.png`), fullPage: true });
        }
  });
