import { expect, test, type CDPSession } from "@playwright/test";

test.use({ hasTouch: true, video: "retain-on-failure" });

function touch(client: CDPSession, type: "touchStart" | "touchMove" | "touchEnd" | "touchCancel", x = 0, y = 0) {
  return client.send("Input.dispatchTouchEvent", {
    type, touchPoints: type === "touchEnd" || type === "touchCancel" ? [] : [{ x, y }],
  });
}

test("a connected profile centres its first and middle sections without floating view buttons", async ({ page }) => {
  await page.goto("/dev/preview/pages/ProfilePage?chrome=0&variant=connected");
  const profile = page.locator(".profile-page");
  const bar = profile.getByRole("tablist", { name: "Profile sections" });
  const tabs = bar.getByRole("tab");
  const selected = bar.getByRole("tab", { selected: true });
  const width = page.viewportSize()!.width;
  const expectCentered = async () => {
    await expect.poll(async () => {
      const tab = await selected.boundingBox();
      return tab ? Math.abs(tab.x + tab.width / 2 - width / 2) : Infinity;
    }).toBeLessThanOrEqual(4);
    await expect(profile.locator("button.grid-fab, button.map-fab, button.filter-fab")).toHaveCount(0);
  };
  await expect(tabs.first()).toHaveAttribute("aria-selected", "true");
  await expectCentered();
  const middle = Math.floor(await tabs.count() / 2);
  for (let index = 1; index <= middle; index++) {
    await tabs.nth(index).click();
    await expect(tabs.nth(index)).toHaveAttribute("aria-selected", "true");
    await expectCentered();
  }
});

test("profile sections page horizontally, yield to vertical scroll, and scrub while held", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.goto("/dev/preview/pages/ProfilePage?chrome=0&variant=own");
  const bar = page.getByRole("tablist", { name: "Profile sections" });
  const selected = bar.locator('[aria-selected="true"]');
  const tabs = bar.getByRole("tab");
  await expect(bar).toBeVisible();
  const initial = await tabs.nth(0).getAttribute("data-tab");
  const second = await tabs.nth(1).getAttribute("data-tab");
  const pager = page.locator(".profile-sections-pager");
  const shown = pager.locator(".profile-section-pane:not([inert])");
  await expect(selected).toHaveAttribute("data-tab", initial!);
  await bar.evaluate((node) => node.scrollIntoView({ block: "start" }));
  const position = async () => {
    const box = (await pager.boundingBox())!;
    return { x: Math.round(box.x + box.width * 0.6), y: Math.round(box.y + 112) };
  };
  let { x, y } = await position();
  const client = await page.context().newCDPSession(page);

  await touch(client, "touchStart", x, y);
  await touch(client, "touchMove", x - 65, y + 4);
  await expect(shown).toHaveCSS("left", /^-6[0-9](\.\d+)?px$/);
  await expect(selected).toHaveAttribute("data-tab", initial!);
  await touch(client, "touchMove", x - 110, y + 6);
  await touch(client, "touchEnd");
  await expect(selected).toHaveAttribute("data-tab", second!);
  await expect(pager).not.toHaveAttribute("data-moving", "true");
  await expect(shown).toHaveCSS("left", "0px");

  // A shorter section can move when the scroll view clamps to its new height.
  ({ x, y } = await position());
  // A short cancelled drag returns both the content and the indicator to the same section.
  await touch(client, "touchStart", x, y);
  await touch(client, "touchMove", x + 34, y);
  await expect(shown).toHaveCSS("left", /^3[0-9](\.\d+)?px$/);
  await touch(client, "touchCancel");
  await expect(pager).not.toHaveAttribute("data-moving", "true");
  await expect(shown).toHaveCSS("left", "0px");
  await expect(selected).toHaveAttribute("data-tab", second!);

  await touch(client, "touchStart", x - 105, y);
  await touch(client, "touchMove", x, y + 2);
  await touch(client, "touchEnd");
  await expect(selected).toHaveAttribute("data-tab", initial!);
  await expect(pager).not.toHaveAttribute("data-moving", "true");
  await expect(shown).toHaveCSS("left", "0px");

  await bar.evaluate((node) => node.scrollIntoView({ block: "center" }));
  const bounds = (await bar.boundingBox())!;
  const barX = Math.round(bounds.x + bounds.width * 0.8);
  const centreY = Math.round(bounds.y + bounds.height / 2);
  const distance = await tabs.nth(1).evaluate((node) => {
    const first = node.previousElementSibling as HTMLElement;
    return (node as HTMLElement).offsetLeft - first.offsetLeft + (node.clientWidth - first.clientWidth) / 2;
  });
  await touch(client, "touchStart", barX, centreY);
  await touch(client, "touchMove", Math.round(barX - distance * 0.2), centreY);
  await expect(selected).toHaveAttribute("data-tab", initial!);
  for (const fraction of [0.4, 0.6, 0.8]) {
    await touch(client, "touchMove", Math.round(barX - distance * fraction), centreY);
  }
  await expect(selected).toHaveAttribute("data-tab", second!);
  await touch(client, "touchEnd");
  await expect.poll(async () => {
    const item = (await selected.boundingBox())!;
    return Math.abs(item.x + item.width / 2 - (bounds.x + bounds.width / 2));
  }).toBeLessThan(2);

  await selected.focus();
  await page.keyboard.press("Home");
  await expect(selected).toHaveAttribute("data-tab", initial!);

  // Native browser scrolling remains available, even with some horizontal movement.
  const before = await pager.evaluate((node) => node.getBoundingClientRect().top);
  const scrollY = Math.round(before + 260);
  await touch(client, "touchStart", x, scrollY);
  for (let travel = 20; travel <= 140; travel += 20) {
    await touch(client, "touchMove", x - travel / 4, scrollY - travel);
  }
  await touch(client, "touchEnd");
  await expect.poll(() => pager.evaluate((node) => node.getBoundingClientRect().top)).toBeLessThan(before - 25);
  await expect(selected).toHaveAttribute("data-tab", initial!);
});
