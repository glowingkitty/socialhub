import { expect } from "@playwright/test";

// Pinch to open the profile circle and the background full screen (owner, 7 Dec 2026): a
// pinch-out opens them exactly like a tap and the viewer starts zoomed. Touch pinches on the
// phone (CDP touch events), a trackpad pinch (Ctrl + wheel) on the desktop.
async function pinchOut(page, locator, device) {
  const box = await locator.boundingBox();
  const x = Math.round(box.x + box.width / 2);
  const y = Math.round(box.y + box.height / 2);
  if (device === "phone") {
    const session = await page.context().newCDPSession(page);
    const points = (spread) => [{ x: x - spread, y, id: 1 }, { x: x + spread, y, id: 2 }];
    await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(20) });
    for (let spread = 24; spread <= 60; spread += 4) {
      await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(spread) });
      await page.waitForTimeout(30);
    }
    await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    await page.mouse.move(x, y);
    await locator.evaluate((el, at) => {
      for (let i = 0; i < 4; i++) el.dispatchEvent(new WheelEvent("wheel", { bubbles: true, cancelable: true, deltaY: -40, ctrlKey: true, clientX: at.x, clientY: at.y }));
    }, { x, y });
  }
}

export default async function steps(page, { device, caption, checkpoint }) {
  await page.goto(new URL("#people", page.url()).href);
  await page.locator(".people-grid .profile-card").first().click();
  const details = page.getByRole("region", { name: "Profile details" });
  await expect(details).toBeVisible();
  await page.waitForTimeout(600);

  caption(device === "phone" ? "Pinch out on the profile picture: it opens full screen, zoomed." : "Trackpad pinch on the profile picture: it opens full screen, zoomed.");
  await pinchOut(page, details.locator(".portrait-edit"), device);
  const picture = page.getByRole("dialog", { name: "Profile picture" });
  await expect(picture).toBeVisible();
  await page.waitForTimeout(1400);
  await checkpoint?.("picture-open");
  await picture.getByRole("button", { name: "Close", exact: true }).click();
  await expect(picture).toHaveCount(0);
  await page.waitForTimeout(500);

  caption("Pinch out on the background: it opens full screen too (a tap does the same).");
  await pinchOut(page, details.locator(".header-bg-edit"), device);
  const background = page.getByRole("dialog", { name: "Profile background" });
  await expect(background).toBeVisible();
  await page.waitForTimeout(1400);
}
