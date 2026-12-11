import { expect } from "@playwright/test";

async function draw(page, points) {
  const box = await page.getByRole("group", { name: "Drawing canvas" }).boundingBox();
  const move = ([x, y], steps = 1) => page.mouse.move(box.x + x * box.width, box.y + y * box.height, { steps });
  await move(points[0]);
  await page.mouse.down();
  for (const point of points.slice(1)) await move(point, 6);
  await page.mouse.up();
}

export default async function steps(page, { caption, checkpoint }) {
  const form = page.getByRole("form", { name: "Create a post" });
  const canvas = page.getByRole("group", { name: "Drawing canvas" });
  await form.getByRole("button", { name: "More", exact: true }).click();
  await page.getByRole("menuitem", { name: "Add a sketch", exact: true }).click();
  await page.getByRole("button", { name: "Blue", exact: true }).click();
  await draw(page, [[.2,.25],[.72,.25],[.71,.69],[.2,.68],[.2,.25]]);
  await expect(canvas.locator("polyline")).toHaveAttribute("points", /^\S+( \S+){4}$/);
  caption("Shape correction turns a rough rectangle into a clean outline.");
  await checkpoint("sketch");
  await page.getByRole("button", { name: "Add sketch", exact: true }).click();
  await expect(form.getByAltText("Photo preview")).toHaveCount(1);
  await form.getByRole("button", { name: "More", exact: true }).click();
  await page.getByRole("menuitem", { name: "Add a sketch", exact: true }).click();
  await page.getByRole("button", { name: "Red", exact: true }).click();
  await draw(page, [[.17,.60],[.78,.41]]);
  await page.getByRole("button", { name: "Add sketch", exact: true }).click();
  await expect(form.getByAltText("Photo preview")).toHaveCount(2);
  caption("Both sketches are attached to the same post.");
  await checkpoint("attachments");
}
