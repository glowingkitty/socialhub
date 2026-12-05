// Proof steps for the 1:1 chat header and chat info (Marco, 5 Dec 2026): "…" and one call button
// (tap voice, hold video), the full-screen chat info with its tabs, Block and Settings → Blocked
// people, the call history lines, and profile Share.
const pause = (page, ms) => page.waitForTimeout(ms);

async function picture(page, color) {
  const bytes = await page.evaluate((color) => {
    const canvas = Object.assign(document.createElement("canvas"), { width: 900, height: 700 });
    const context = canvas.getContext("2d");
    context.fillStyle = color;
    context.fillRect(0, 0, 900, 700);
    context.fillStyle = "#fed796";
    context.beginPath();
    context.arc(640, 220, 110, 0, Math.PI * 2);
    context.fill();
    return canvas.toDataURL("image/png").split(",")[1];
  }, color);
  return { name: `photo-${color.slice(1)}.png`, mimeType: "image/png", buffer: Buffer.from(bytes, "base64") };
}

export default async function steps(page, { caption, checkpoint }) {
  const open = async (name) => {
    await page.getByRole("button", { name: new RegExp(`^Open conversation with ${name}(,|$)`) }).first().click();
    await page.getByRole("log", { name: "Messages" }).waitFor();
  };
  await open("Lena");
  caption("Top right: “…” and one call button");
  await pause(page, 1500);
  await checkpoint?.("header");
  caption("Tap: a voice call");
  const call = page.getByRole("button", { name: "Call Lena" });
  await call.click();
  await page.getByRole("dialog", { name: /^Call with / }).getByRole("status").filter({ hasText: /^0:0\d$/ }).waitFor({ timeout: 10_000 });
  await pause(page, 1500);
  await page.getByRole("button", { name: "End call" }).click();
  await pause(page, 1500);
  caption("Press and hold: a video call");
  await call.hover();
  await page.mouse.down();
  await pause(page, 900);
  await page.mouse.up();
  await page.getByRole("dialog", { name: /^Call with / }).getByRole("status").filter({ hasText: /^0:0\d$/ }).waitFor({ timeout: 10_000 });
  await pause(page, 1500);
  await page.getByRole("button", { name: "End call" }).click();
  await pause(page, 1500);
  caption("The history says voice or video");
  await pause(page, 2000);
  await checkpoint?.("call-lines");

  caption("Share a photo and a link");
  await page.getByLabel("Choose an attachment").setInputFiles([await picture(page, "#346a63"), await picture(page, "#9b3d2e")]);
  await page.getByRole("dialog", { name: /^Send to / }).getByRole("button", { name: "Send", exact: true }).click();
  await page.locator(".cm-tile[data-state=\"ready\"]").last().waitFor({ timeout: 30_000 });
  await page.getByRole("textbox", { name: "Message", exact: true }).fill("Menu for Friday: https://example.org/menu");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await pause(page, 1000);

  caption("“…” opens chat info, full screen");
  await page.getByRole("button", { name: "Chat info" }).click();
  const info = page.getByRole("region", { name: "Chat info for Lena" });
  await info.waitFor();
  await pause(page, 1800);
  await checkpoint?.("chat-info");
  for (const tab of ["Files", "Voice messages", "Links"]) {
    caption(tab);
    await info.getByRole("tab", { name: new RegExp(`^${tab}`) }).click();
    await pause(page, 1300);
  }
  await checkpoint?.("links");
  caption("Media opens the viewer; swipe right closes it");
  await info.getByRole("tab", { name: /^Media/ }).click();
  await info.getByRole("button", { name: /^Photo from you/ }).last().click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen chat media" });
  await viewer.waitFor();
  await pause(page, 1200);
  await viewer.getByRole("button", { name: "Next media" }).click().catch(() => {});
  await pause(page, 1000);
  const box = await viewer.boundingBox();
  await page.mouse.move(box.x + 40, box.y + box.height / 2);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width * 0.65, box.y + box.height / 2, { steps: 20 });
  await page.mouse.up();
  await pause(page, 1200);

  caption("Block asks first; they aren’t told");
  await info.getByRole("button", { name: /^Block Lena/ }).click();
  await pause(page, 1500);
  await checkpoint?.("block-confirm");
  await page.getByRole("dialog", { name: "Block Lena?" }).getByRole("button", { name: "Block", exact: true }).click();
  await pause(page, 1200);
  await info.getByRole("button", { name: "Back to the chat with Lena" }).click();
  caption("The chat: no composer, no call button");
  await pause(page, 1800);
  await checkpoint?.("blocked-chat");
  caption("Unblock here or in Settings → Blocked people");
  await page.getByTestId("chat-blocked").getByRole("button", { name: "Unblock" }).click();
  await pause(page, 1500);

  caption("Profile: Share their public profile");
  await page.locator(".chat-header .partner").click();
  await page.getByRole("button", { name: /^Share$/ }).click();
  await pause(page, 2000);
  await checkpoint?.("profile-share");
}
