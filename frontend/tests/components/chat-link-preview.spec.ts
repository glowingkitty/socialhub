import { expect, test } from "@playwright/test";

test("the bare link card shows the destination with no requests to the linked site", async ({ page }) => {
  const requests: string[] = [];
  page.on("request", (request) => { if (new URL(request.url()).hostname === "example.com") requests.push(request.url()); });
  await page.goto("/dev/preview/ChatLinkCard?chrome=0&variant=titled");
  const card = page.getByRole("link", { name: "Repair workshop checklist example.com" });
  await expect(card).toBeVisible();
  await expect(card).toHaveAttribute("href", "https://example.com/repair-guide");
  await expect(card).toHaveAttribute("rel", "noopener noreferrer");
  expect(requests).toEqual([]);
});
