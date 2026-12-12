import { expect } from "@playwright/test";

async function draw(page, points) {
  await page.mouse.move(...points[0]);
  await page.mouse.down();
  for (const point of points.slice(1)) await page.mouse.move(...point, { steps: 3 });
  await page.mouse.up();
}

export default async function steps(page, { caption, checkpoint }) {
  const base = page.url();
  const canvas = page.getByRole("group", { name: "Drawing canvas" });
  await expect(canvas).toBeVisible();
  const { x, y, width, height } = await canvas.boundingBox();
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

  await page.goto(new URL("/chats", base).href);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const play = page.getByRole("button", { name: "Speak message", exact: true });
  await expect(play.first()).toBeVisible();
  // Local headless Chrome can pull the pack too quickly to open the details sheet.
  // Limit throughput while keeping the real upstream requests and downloaded bytes.
  const network = await page.context().newCDPSession(page);
  await network.send("Network.emulateNetworkConditions", {
    offline: false, latency: 40, downloadThroughput: 7_000_000, uploadThroughput: 2_000_000,
  });
  await play.first().click();
  const consent = page.getByRole("dialog", { name: "Download speech model?" });
  await expect(consent).toContainText("401 MB");
  caption("Read-aloud asks before downloading the 401 MB speech model.");
  await checkpoint("consent");
  await consent.getByRole("button", { name: "Download", exact: true }).click();
  const ring = page.getByRole("button", { name: /Speech download, [1-9][0-9]?%/ });
  await expect(ring).toBeVisible({ timeout: 20_000 });
  await expect(play.first()).toBeDisabled();
  caption("The selected play button shows download progress. Other read-aloud buttons are disabled.");
  await checkpoint("ring");
  await page.waitForTimeout(1400);
  await ring.click();
  const details = page.getByRole("dialog", { name: "Speech model download" });
  await expect(details).toContainText("MB/s");
  await expect(details.getByRole("progressbar")).not.toHaveJSProperty("value", 0);
  caption("Tap the ring for downloaded megabytes, speed and cancel.");
  await checkpoint("details");
  await page.waitForTimeout(1800);
  await details.getByRole("button", { name: "Cancel download" }).click();
  await expect(page.getByRole("dialog", { name: "Speech model download" })).toHaveCount(0);
  await expect(play.first()).toBeEnabled();
  caption("Cancel returns the chat’s read-aloud controls to their ready-to-use state.");
}
