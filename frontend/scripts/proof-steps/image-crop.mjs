import assert from "node:assert/strict";

export default async function imageCrop(page, { device, caption, checkpoint }) {
  const crop = page.getByRole("group", { name: /Crop area/ });
  await crop.waitFor();
  await checkpoint("ready");
  const box = await crop.boundingBox();
  const x = box.x + box.width / 2;
  const y = box.y + box.height / 2;
  const zoom = () => crop.getAttribute("data-zoom");

  if (device === "phone") {
    const touch = await page.context().newCDPSession(page);
    const finger = (id, x, y) => ({ id, x, y });
    const spread = box.width * 0.1;
    const points = (distance) => [finger(1, x - distance, y), finger(2, x + distance, y)];
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [points(spread)[0]] });
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(spread) });
    caption("Pinch to zoom. The crop frame stays in place.");
    for (let step = 1; step <= 20; step++) {
      await touch.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(spread * (1 + step / 20)) });
    }
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    caption("Use the scroll wheel to zoom around the pointer.");
    await page.mouse.move(x, y);
    const previous = Number(await zoom());
    await page.mouse.wheel(0, -240);
    await page.waitForFunction((initial) => Number(document.querySelector(".photo-editor-crop")?.dataset.zoom) > initial, previous);
  }
  assert.ok(Number(await zoom()) > 1.5);
  await checkpoint("zoomed");

  caption("Drag to move the photo beneath the fixed frame.");
  const oldX = Number(await crop.getAttribute("data-x"));
  if (device === "phone") {
    const touch = await page.context().newCDPSession(page);
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
    for (let step = 1; step <= 18; step++) {
      await touch.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ x: x - step * box.width / 90, y }] });
    }
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    await page.mouse.move(x, y);
    await page.mouse.down();
    await page.mouse.move(x - box.width / 5, y, { steps: 18 });
    await page.mouse.up();
  }
  assert.ok(Number(await crop.getAttribute("data-x")) > oldX);
  assert.deepEqual(await crop.boundingBox(), box);
  await checkpoint("panned");

  caption("Change the crop shape. The photo recenters.");
  await page.getByRole("button", { name: "Square", exact: true }).click();
  assert.equal(await zoom(), "1");
  const square = await crop.boundingBox();
  assert.ok(Math.abs(square.width - square.height) < 1);
}
