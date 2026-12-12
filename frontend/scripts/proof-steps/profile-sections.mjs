export default async function steps(page, { device, caption, checkpoint }) {
  const bar = page.getByRole("tablist", { name: "Profile sections" });
  if (!(await bar.count())) await page.goto(new URL("/profile", page.url()).href);
  await bar.waitFor();
  const selected = bar.locator('[aria-selected="true"]');
  const tabs = bar.getByRole("tab");
  const second = await tabs.nth(1).getAttribute("data-tab");
  const third = await tabs.nth(2).getAttribute("data-tab");
  const pager = page.locator(".profile-sections-pager");
  await bar.evaluate((node) => node.scrollIntoView({ block: "center" }));
  await checkpoint("posts");
  const expectSelected = (name) => page.locator(`[role="tab"][data-tab="${name}"][aria-selected="true"]`).waitFor();
  const client = device === "phone" ? await page.context().newCDPSession(page) : null;

  async function drag(x, y, travel, held) {
    x = Math.round(x);
    y = Math.round(y);
    if (client) {
      await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
      for (let step = 1; step <= 14; step++) {
        await client.send("Input.dispatchTouchEvent", {
          type: "touchMove", touchPoints: [{ x: Math.round(x + travel * step / 14), y }],
        });
      }
      await held?.();
      await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    } else {
      await page.mouse.move(x, y);
      await page.mouse.down();
      await page.mouse.move(x + travel, y, { steps: 14 });
      await held?.();
      await page.mouse.up();
    }
  }

  if (client) {
    caption("Swipe the profile content left. The neighbouring section moves with the touch.");
    const body = await pager.boundingBox();
    await drag(body.x + body.width * 0.8, body.y + 127, -155);
  } else {
    caption("Selecting a section centres its label.");
    await tabs.nth(1).click();
  }
  await expectSelected(second);
  await page.waitForTimeout(380);
  await checkpoint("switched");

  await bar.evaluate((node) => node.scrollIntoView({ block: "center" }));
  const bounds = await bar.boundingBox();
  const distance = await tabs.nth(2).evaluate((node) => {
    const previous = node.previousElementSibling;
    return node.offsetLeft - previous.offsetLeft + (node.offsetWidth - previous.offsetWidth) / 2;
  });
  caption("Drag the section labels. The section changes while the drag is still held.");
  await drag(bounds.x + bounds.width * 0.8, bounds.y + bounds.height / 2, -distance * 0.78, async () => {
    await expectSelected(third);
    await checkpoint("held");
    await page.waitForTimeout(650);
  });
  caption("Release to snap the active label to the centre.");
  await page.waitForFunction(() => {
    const strip = document.querySelector(".profile-sections-bar");
    const label = strip?.querySelector('[aria-selected="true"]')?.getBoundingClientRect();
    const box = strip?.getBoundingClientRect();
    return !!label && !!box && Math.abs(label.x + label.width / 2 - box.x - box.width / 2) < 2;
  });
  await selected.waitFor();
}
