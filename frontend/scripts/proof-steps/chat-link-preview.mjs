import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const site = "https://preview.example.com/checklist";
  await page.route(site, (route) => route.fulfill({
    contentType: "text/html",
    headers: { "Access-Control-Allow-Origin": "*" },
    body: '<title>Repair workshop checklist</title><meta property="og:image" content="/thumb.jpg">',
  }));
  const image = await page.evaluate(() => {
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = 80;
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = "#167b80";
    ctx.fillRect(0, 0, 80, 80);
    ctx.strokeStyle = "#fff";
    ctx.lineWidth = 6;
    ctx.strokeRect(20, 10, 40, 60);
    ctx.beginPath();
    ctx.moveTo(29, 41);
    ctx.lineTo(37, 49);
    ctx.lineTo(51, 30);
    ctx.stroke();
    return canvas.toDataURL("image/jpeg").split(",")[1];
  });
  await page.route("https://preview.example.com/thumb.jpg", (route) => route.fulfill({
    contentType: "image/jpeg", headers: { "Access-Control-Allow-Origin": "*" }, body: Buffer.from(image, "base64"),
  }));
  await page.locator('.chat-item[aria-label*="Christopher"]').click();
  const composer = page.getByRole("textbox", { name: "Message", exact: true });
  const send = page.getByRole("button", { name: "Send", exact: true });
  const messages = page.getByRole("log", { name: "Messages" });
  caption("Sending a URL on its own produces a clickable domain card.");
  await composer.fill("https://example.com/repair-guide");
  await send.click();
  await expect(messages.getByRole("link", { name: "example.com" })).toHaveAttribute("href", "https://example.com/repair-guide");
  await page.evaluate(() => Promise.all(document.getAnimations()
    .filter((animation) => Number.isFinite(animation.effect?.getComputedTiming().endTime))
    .map((animation) => animation.finished.catch(() => {}))));
  await checkpoint("domain");
  await page.waitForTimeout(1900);

  caption("Choose Add link preview to fetch the title and thumbnail from this device.");
  await composer.fill(site);
  await page.getByRole("button", { name: "Add link preview" }).click();
  await expect(page.getByRole("button", { name: "Remove link preview" })).toBeVisible();
  await expect(page.locator(".chat-link-draft .chat-link-thumbnail")).toBeVisible();
  await checkpoint("draft");
  await page.waitForTimeout(1900);

  caption("The title and thumbnail go with the message and show inside its link card.");
  await send.click();
  const card = messages.getByRole("link", { name: "Repair workshop checklist preview.example.com" });
  await expect(card).toHaveAttribute("href", site);
  await expect(card.locator("img")).toHaveAttribute("src", /^data:image\/jpeg;base64,/);
  await checkpoint("sent");
  await page.waitForTimeout(1900);
}
