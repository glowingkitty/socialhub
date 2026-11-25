import { expect } from "@playwright/test";

export default async function postsActions(page, { caption, checkpoint }) {
  const main = page.locator("#main-content");
  const pin = main.locator("[data-pinned-post]");
  const actions = pin.locator("footer button");
  await expect(actions).toHaveCount(3);
  await expect(actions.nth(1)).toHaveText("1 · Lena");
  await expect(actions.nth(2)).toHaveText(/Share/);
  await actions.last().scrollIntoViewIfNeeded();
  caption("The latest post has Like, Comments and Share in one row.");
  await checkpoint("actions");
  await page.waitForTimeout(600);
  await actions.nth(1).click();
  await expect(pin.getByRole("region", { name: "Comments" })).toBeInViewport();
  caption("Comments expand and scroll into view.");
  await page.waitForTimeout(850);
  await actions.last().click();
  const share = pin.getByRole("region", { name: "Share post" });
  const qr = share.getByRole("img", { name: "QR code for this post" });
  await expect(qr).toBeInViewport({ ratio: 1 });
  await expect(pin.getByRole("region", { name: "Comments" })).toHaveCount(0);
  await expect.poll(() => share.evaluate((element) => {
    const panel = element.getBoundingClientRect();
    const top = document.querySelector(".app-header").getBoundingClientRect().bottom;
    const bottom = document.querySelector(".bottom-nav").getBoundingClientRect().top;
    return Math.abs((panel.top + panel.bottom - top - bottom) / 2);
  })).toBeLessThan(5);
  await share.getByRole("button", { name: "Christopher", exact: true }).click();
  await share.getByRole("button", { name: "Friday Makers, group" }).click();
  const send = share.getByRole("button", { name: "Send", exact: true });
  await expect(send).toBeEnabled();
  caption("Share centers the QR and lets you choose a contact and a group.");
  await checkpoint("share");
  await page.waitForTimeout(800);
  await send.click();
  await expect(share.getByText("Sent to Christopher and Friday Makers.")).toBeVisible();
  caption("Send adds the link to both fixture chats on this device.");
  await page.waitForTimeout(850);
  await actions.last().click();
  await expect(share).toHaveCount(0);

  const shell = page.locator(".app-shell");
  await shell.locator("> .grid-fab").click();
  const tile = main.locator(".post-grid-tile").first();
  await expect(tile).toHaveAttribute("data-pinned-post", "true");
  await tile.scrollIntoViewIfNeeded();
  await expect(tile).toBeInViewport({ ratio: 0.8 });
  caption("In grid view the latest post is the first square tile.");
  await checkpoint("grid");
  await page.waitForTimeout(800);

  await shell.locator("> .map-fab").click();
  const map = main.getByRole("region", { name: "Map of posts" });
  await expect(map).toBeVisible();
  await shell.locator("> .filter-fab").click();
  await page.getByRole("textbox", { name: "Search posts" }).fill("labelled the spare tools");
  await page.getByRole("button", { name: "Show results" }).click();
  const latest = map.locator(".latest-post-marker .post-map-time");
  await expect(latest).toBeInViewport({ ratio: 1 });
  caption("Focus a post on the map to see its time beside the avatar.");
  await checkpoint("map");
}
