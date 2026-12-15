import { expect } from "@playwright/test";

async function draw(page, points) {
  await page.mouse.move(...points[0]);
  await page.mouse.down();
  for (const point of points.slice(1)) await page.mouse.move(...point, { steps: 3 });
  await page.mouse.up();
}

export default async function steps(page, { caption, checkpoint }) {
  const canvas = page.getByRole("group", { name: "Drawing canvas" });
  await expect(canvas).toBeVisible();
  const { x, y, width, height } = await canvas.locator(".drawing-paper").boundingBox();
  const coords = (pairs) => pairs.map(([u, v]) => [x + width * u, y + height * v]);
  const ink = canvas.locator("polyline");
  caption("Draw several imperfect shapes in one sketch.");
  await draw(page, coords([[.09,.22],[.19,.24],[.24,.21],[.33,.23],[.41,.22]]));
  await draw(page, coords([[.10,.71],[.15,.59],[.21,.47],[.29,.62],[.35,.73],[.25,.72],[.11,.72]]));
  await draw(page, coords([[.54,.18],[.66,.19],[.77,.18],[.84,.20],[.84,.31],[.82,.38],[.70,.37],[.54,.38],[.54,.26],[.55,.19]]));
  await draw(page, coords(Array.from({ length: 19 }, (_, i) => {
    const angle = 6.03 * i / 18;
    return [.68 + (.12 + (i % 3) * .003) * Math.cos(angle), .66 + .11 * Math.sin(angle)];
  })));
  await expect(ink).toHaveCount(4);
  for (const [index, count] of [2, 4, 5, 73].entries()) {
    await expect(ink.nth(index)).toHaveAttribute("points", new RegExp(`^(\\S+ ){${count - 1}}\\S+$`));
  }
  caption("The line, triangle, rectangle and oval each snap when the stroke ends.");
  await checkpoint("shapes");
}
