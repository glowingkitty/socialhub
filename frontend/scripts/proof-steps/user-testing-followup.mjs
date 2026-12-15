import { expect } from "@playwright/test";

export default async function (page, { caption, checkpoint }) {
  const view = page.url();
  if (view.includes("/dev/preview/PostComposer")) {
    const tools = page.getByRole("group", { name: "Post attachments and audience" });
    await expect(tools.getByRole("button")).toHaveCount(5);
    caption("The composer has four tools and a separate Post button.");
    await tools.getByRole("button", { name: "Add", exact: true }).click();
    await expect(page.getByRole("button", { name: "Reference a project" })).toBeVisible();
    await checkpoint("composer-more");
    await page.getByRole("button", { name: "Add a sketch", exact: true }).click();
    const board = page.getByRole("group", { name: "Drawing canvas" });
    await expect(board).toBeVisible();
    await board.evaluate((element) => Promise.allSettled(
      (element.closest("dialog")?.getAnimations() ?? []).map((animation) => animation.finished)
    ));
    const box = await board.locator(".drawing-paper").boundingBox();
    const left = box.x + box.width * 0.1;
    const top = box.y + box.height * 0.2;
    await page.mouse.move(left, top);
    await page.mouse.down();
    for (const [x, y] of [[85, 0], [85, 55], [0, 55], [0, 0]]) {
      await page.mouse.move(left + x, top + y, { steps: 6 });
    }
    await page.mouse.up();
    const center = box.x + box.width * 0.7;
    await page.mouse.move(center + 30, top + 55);
    await page.mouse.down();
    for (let i = 1; i <= 30; i++) {
      const angle = i * (2 * Math.PI - 0.32) / 30;
      await page.mouse.move(center + 30 * Math.cos(angle), top + 55 + 29 * Math.sin(angle));
    }
    await page.mouse.up();
    await expect(board.locator("polyline").first()).toHaveAttribute("points", /^(\S+ ){4}\S+$/);
    await expect(board.locator("polyline").last()).toHaveAttribute("points", /^(\S+ ){72}\S+$/);
    caption("The second stroke snaps into a circle after the rectangle.");
    await checkpoint("both-shapes-corrected");
    await page.getByRole("button", { name: "Add sketch", exact: true }).click();
    await expect(tools.getByRole("button", { name: "Add", exact: true })).toHaveAttribute("data-extra-attached", "true");
    caption("The More button gains a dot after the sketch is attached.");
    await checkpoint("composer-attachment-dot");
    return;
  }
  if (view.includes("/dev/preview/PostMediaViewer")) {
    const viewer = page.getByRole("dialog").first();
    const share = viewer.getByRole("button", { name: "Share", exact: true });
    await expect(share).toHaveText("");
    await share.click();
    await viewer.getByRole("button", { name: "QR code for this post" }).click();
    const qr = page.locator("dialog.post-qr-fullscreen");
    await expect(qr).toBeVisible();
    await qr.evaluate((node) => Promise.allSettled(node.getAnimations().map((animation) => animation.finished)));
    caption("The icon-only Share button reveals a QR code that opens full screen.");
    await checkpoint("fullscreen-qr");
    await page.locator("dialog.post-qr-fullscreen").getByRole("button", { name: "Close" }).click();
    await expect(page.locator("dialog.post-qr-fullscreen")).toHaveCount(0);
    caption("A second tap closes the fullscreen code.");
    return;
  }
  if (view.includes("/dev/preview/PostCard")) {
    await expect(page.getByText("Also posted on")).toHaveCount(0);
    await page.getByRole("button", { name: "Post details" }).click();
    const details = page.getByRole("dialog", { name: "Post details" });
    for (const service of ["Instagram", "Mastodon", "Bluesky"]) {
      await expect(details.getByRole("link", { name: service, exact: true })).toHaveAttribute("target", "_blank");
    }
    caption("The globe with a plus opens the audience and links to the external posts.");
    await checkpoint("post-external-details");
    return;
  }
  if (view.endsWith("#posts")) {
    const row = page.locator(".latest-own-open").first();
    await expect(row).toBeVisible();
    await row.click();
    const viewer = page.locator("dialog.media-viewer");
    const own = page.getByRole("dialog", { name: "Your latest post" });
    await own.getByRole("button", { name: /next/i }).click();
    await expect(viewer.locator(".viewer-item")).toBeVisible();
    caption("The latest own post advances into the nearby feed.");
    await checkpoint("next-feed-post");
    return;
  }
  const add = page.getByRole("button", { name: "Add contact", exact: true });
  await add.click();
  const importItem = page.getByRole("link", { name: "Import instead", exact: true });
  await expect(importItem).toBeVisible();
  caption("The Add contact sheet offers Import instead.");
  await checkpoint("people-add-sheet");
  await importItem.click();
  for (const name of ["Device contacts", "Signal", "Telegram", "Profile screenshot"]) {
    await expect(page.getByRole("button", { name: new RegExp(name, "i") })).toBeVisible();
  }
  caption("The import picker offers device contacts, Signal, Telegram and profile screenshots.");
  await checkpoint("import-sources");
}
