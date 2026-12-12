// Proof steps for the back swipe and the chat list order (owner, 12 Dec 2026; used by
// proof-capture.mjs --hash chats; tests/flows/edge-swipe-back.spec.ts): on the phone a slow edge
// swipe drags the chat out with the list behind it, short of half it snaps back, past half it
// goes back; the chat you just wrote in is now first. A chat opened from a profile shows the
// profile behind it. Laptop: the list order only (pages sit in the side pane there).
async function edgeSwipe(page, session, to, ms = 900, hold = 250, whileHeld) {
  const y = 430;
  const frames = Math.round(ms / 16);
  const touch = (type, x) => session.send("Input.dispatchTouchEvent", { type, touchPoints: x === undefined ? [] : [{ x, y, id: 1 }] });
  await touch("touchStart", 4);
  for (let i = 1; i <= frames; i++) {
    const t = i / frames;
    const ease = t < 0.5 ? 2 * t * t : 1 - (-2 * t + 2) ** 2 / 2;
    await touch("touchMove", 4 + (to - 4) * ease);
    await page.waitForTimeout(16);
  }
  await page.waitForTimeout(hold);
  if (whileHeld) await whileHeld();
  await touch("touchEnd");
  await page.waitForTimeout(800);
}

export default async function steps(page, { device, width, caption, checkpoint }) {
  const rows = page.locator(".chat-swipe-row");
  await rows.first().waitFor();
  caption("Chats: newest message first, sent or received; pinned chats stay on top");
  await page.waitForTimeout(1200);
  await checkpoint("list-before");
  await page.getByRole("button", { name: /^Open conversation with Lena/ }).first().click();
  const field = page.getByRole("textbox", { name: "Message", exact: true });
  await field.waitFor();
  caption("Writing to Lena …");
  await field.fill("See you at the garden on Sunday!");
  await page.keyboard.press("Enter");
  await page.getByRole("log", { name: "Messages" }).getByText("See you at the garden on Sunday!").waitFor();
  await page.waitForTimeout(700);
  if (device === "laptop") {
    caption("… moves her chat to the top of the list");
    await page.waitForTimeout(1500);
    await checkpoint("list-after");
    return;
  }
  const session = await page.context().newCDPSession(page);
  caption("Swipe from the left edge: the chat follows the finger, the list shows behind it");
  await edgeSwipe(page, session, width * 0.4, 1100, 400, () => checkpoint("mid-swipe-chat"));
  caption("Let go before halfway: it snaps back");
  await page.waitForTimeout(600);
  caption("Past halfway: back to the list, Lena's chat now first");
  await edgeSwipe(page, session, width * 0.8, 900, 150);
  await page.waitForTimeout(900);
  await checkpoint("list-after");
  caption("A chat opened from a profile: the profile shows behind it");
  await page.goto(new URL("/?panel=profile:lena&person=lena#people", page.url()).href);
  const pane = page.locator("#context-pane");
  await pane.getByRole("button", { name: "Message", exact: true }).first().click();
  await field.waitFor();
  await page.waitForTimeout(700);
  await edgeSwipe(page, session, width * 0.45, 1100, 500, () => checkpoint("mid-swipe-profile-behind"));
  await page.waitForTimeout(400);
  await edgeSwipe(page, session, width * 0.8, 800, 100);
  await pane.getByText("Lena").first().waitFor();
  await page.waitForTimeout(1000);
  await checkpoint("profile-again");
}
