const pause = (page, ms) => page.waitForTimeout(ms);

/** Drag the request card sideways with the mouse, in small steps (the tilt shows on the way). */
async function swipe(page, dx) {
  const box = await page.getByTestId("request-card").boundingBox();
  const x = box.x + box.width / 2, y = box.y + box.height / 2;
  await page.mouse.move(x, y);
  await page.mouse.down();
  for (let i = 1; i <= 24; i++) {
    await page.mouse.move(x + (dx * i) / 24, y + 2);
    await pause(page, 22);
  }
  await page.mouse.up();
}

export default async function steps(page, { caption, checkpoint }) {
  await page.context().grantPermissions(["clipboard-read", "clipboard-write"]).catch(() => {});
  caption("Share: the QR code, Share invite link, the private photo and name, no username");
  await page.getByRole("button", { name: "Share your profile" }).first().click();
  const share = page.getByRole("region", { name: "Share profile" });
  await share.locator(".qr").waitFor();
  await pause(page, 1500);
  await checkpoint?.("share");
  caption("One personal link for everyone, valid 7 days");
  await share.getByRole("button", { name: "Share invite link" }).click();
  await pause(page, 1400);
  await checkpoint?.("share-copied");
  caption("Reset invalidates the old link at once");
  await share.getByRole("button", { name: "Reset invite link" }).click();
  await pause(page, 1200);
  await checkpoint?.("reset");
  await page.getByRole("dialog", { name: "Reset invite link" }).getByRole("button", { name: "Reset link" }).click();
  await pause(page, 900);
  caption("The bottom circle only while requests are pending");
  await share.getByRole("button", { name: /people say you’ve met/ }).click();
  // One request stack: the demo's message request comes first; decline it to reach "says you've met".
  await page.getByTestId("message-request-card").or(page.getByTestId("request-card")).first().waitFor();
  if (await page.getByTestId("message-request-card").isVisible())
    await page.getByRole("button", { name: /^Decline message request from/ }).click();
  await page.getByTestId("request-card").waitFor();
  await pause(page, 1400);
  await checkpoint?.("cards");
  caption("Swipe left: reject, silently");
  await swipe(page, -170);
  await pause(page, 1200);
  caption("Swipe right: we've met");
  await swipe(page, 170);
  await page.getByRole("textbox", { name: "Name", exact: true }).waitFor();
  caption("Accepting opens where you met, prefilled with their private name and photo");
  await pause(page, 1800);
  await checkpoint?.("where-met");
  await page.getByRole("button", { name: "Back to people" }).click();
  await page.getByTestId("request-card").waitFor();
  caption("Buttons and keys work too: ← reject, → accept");
  await page.getByTestId("request-card").focus();
  await pause(page, 700);
  await page.keyboard.press("ArrowLeft");
  await pause(page, 1200);
  caption("Settings lists rejected requests to undo");
  await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.getByRole("button", { name: "Privacy and security", exact: true }).click();
  await menu.getByRole("group", { name: "Rejected requests" }).scrollIntoViewIfNeeded();
  await pause(page, 1500);
  await checkpoint?.("rejected");
  await menu.getByRole("button", { name: /^Undo reject:/ }).first().click();
  await pause(page, 1200);
  await menu.getByRole("button", { name: "Back to Settings" }).click();
  await menu.getByRole("button", { name: "Notifications and reminders", exact: true }).click();
  await menu.getByRole("group", { name: "Email notifications" }).scrollIntoViewIfNeeded();
  caption("Email only when no app is installed; the email names no one");
  await pause(page, 1500);
  await checkpoint?.("email");
}
