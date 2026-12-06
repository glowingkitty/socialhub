// Proof steps for the encryption state (owner, 6 Dec 2026; docs/reports/post-quantum.md §8): the
// same screens on the hybrid suite ("Post-quantum end-to-end encrypted") and on the classical
// suite ("End-to-end encrypted" with the upgrade hint), from the component previews.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const origin = new URL(page.url()).origin;
  const show = async (path, text, state) => {
    await page.goto(`${origin}/dev/preview/${path}`);
    await page.waitForLoadState("networkidle").catch(() => {});
    await page.evaluate(() => document.fonts.ready);
    caption(text);
    await pause(page, 1400);
    await checkpoint?.(state);
  };
  await show("ChatInfo?chrome=0&variant=postQuantum", "Chat info: every member on the hybrid suite", "chat-info-pq");
  await show("ChatInfo?chrome=0&variant=classical", "Chat info: someone on an outdated app", "chat-info-classical");
  await show("GroupInfo?chrome=0&variant=postQuantum", "Group info: post-quantum", "group-pq");
  await show("CallScreen?chrome=0&variant=incoming", "Incoming call: post-quantum", "call-incoming-pq");
  await show("CallScreen?chrome=0&variant=incomingClassical", "Incoming call: classical fallback", "call-incoming-classical");
  await show("CallScreen?chrome=0", "Running call", "call-pq");
  await page.getByRole("button", { name: "Call options" }).click();
  await page.getByRole("menuitem", { name: "Verify encryption" }).click();
  caption("Verify encryption names the state");
  await pause(page, 1400);
  await checkpoint?.("call-verify-pq");
}
