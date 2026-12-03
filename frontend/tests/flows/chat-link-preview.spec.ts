import { expect, test } from "@playwright/test";

const address = "https://preview.example.com/checklist";

test("a rich link preview is fetched only on request, and the sent card keeps it", async ({ page }) => {
  let htmlRequests = 0;
  let imageRequests = 0;
  await page.route(address, (route) => {
    htmlRequests += 1;
    return route.fulfill({ contentType: "text/html", headers: { "Access-Control-Allow-Origin": "*" },
      body: '<title>Workshop checklist</title><meta property="og:image" content="/thumb.jpg"><img src="/tracking.jpg">' });
  });
  await page.goto("/#chats");
  const bytes = await page.evaluate(() => {
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = 24;
    return canvas.toDataURL("image/jpeg").split(",")[1];
  });
  await page.route("https://preview.example.com/thumb.jpg", (route) => {
    imageRequests += 1;
    return route.fulfill({ contentType: "image/jpeg", headers: { "Access-Control-Allow-Origin": "*" },
      body: Buffer.from(bytes, "base64") });
  });
  let incidental = 0;
  await page.route("https://preview.example.com/tracking.jpg", (route) => { incidental += 1; return route.abort(); });
  await page.locator('.chat-item[aria-label*="Christopher"]').click();
  const draft = page.getByRole("textbox", { name: "Message", exact: true });
  const send = page.getByRole("button", { name: "Send", exact: true });
  const log = page.getByRole("log", { name: "Messages" });
  await draft.fill(address);
  const add = page.getByRole("button", { name: "Add link preview" });
  await expect(add).toBeVisible();
  expect(htmlRequests).toBe(0);
  await add.click();
  await expect(page.getByRole("button", { name: "Remove link preview" })).toBeVisible();
  await expect(page.locator(".chat-link-draft .chat-link-thumbnail")).toBeVisible();
  await page.getByRole("button", { name: "Remove link preview" }).click();
  await send.click();
  const domainCard = log.getByRole("link", { name: "preview.example.com", exact: true });
  await expect(domainCard).toHaveAttribute("href", address);
  await draft.fill(address);
  await add.click();
  await expect(page.locator(".chat-link-draft .chat-link-thumbnail")).toBeVisible();
  await send.click();
  const richCard = log.getByRole("link", { name: "Workshop checklist preview.example.com" });
  await expect(richCard).toHaveAttribute("href", address);
  await expect(richCard.locator("img")).toHaveAttribute("src", /^data:image\/jpeg;base64,/);
  expect([htmlRequests, imageRequests, incidental]).toEqual([2, 2, 0]);
});

test("an unavailable preview leaves the URL sendable", async ({ page }) => {
  await page.route(address, (route) => route.abort());
  await page.goto("/#chats");
  await page.locator('.chat-item[aria-label*="Christopher"]').click();
  await page.getByRole("textbox", { name: "Message", exact: true }).fill(address);
  await page.getByRole("button", { name: "Add link preview" }).click();
  await expect(page.getByText("Preview unavailable. The link can still be sent.")).toBeVisible();
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await expect(page.getByRole("log", { name: "Messages" }).getByRole("link", { name: "preview.example.com" })).toBeVisible();
});
