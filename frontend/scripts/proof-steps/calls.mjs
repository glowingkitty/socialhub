// Proof steps for one-to-one voice calls (docs/specs/calls.md), demo mode: call from the chat
// header, ringing, the running call with its security code, mute, minimise to the floating
// tile, back, hang up and the history line; then an incoming call.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  caption("A one-to-one chat has a call button in its header");
  await pause(page, 1200);
  await page.getByRole("button", { name: "Voice call with Lena" }).click();
  caption("Calling… then Ringing…; the tab bar hides");
  await pause(page, 2200);
  await checkpoint?.("ringing");
  await page.getByRole("dialog", { name: /^Call with / }).getByRole("status").filter({ hasText: /^0:0\d$/ }).waitFor({ timeout: 10_000 });
  caption("Connected: both sides see the same four emoji (the security code)");
  await pause(page, 2200);
  await checkpoint?.("active");
  await page.getByRole("button", { name: "Mute" }).click();
  caption("Mute");
  await pause(page, 1000);
  await page.getByRole("button", { name: "Minimise call" }).click();
  caption("Minimised: the call stays in a floating tile above every section");
  await pause(page, 1800);
  await checkpoint?.("pip");
  await page.getByRole("button", { name: /^Return to call with Lena/ }).click();
  await pause(page, 900);
  await page.getByRole("button", { name: "End call" }).click();
  caption("Hang up: the chat shows “Voice call” with its length");
  await pause(page, 3400);
  await checkpoint?.("history");
  await page.goto(page.url().replace(/[?#].*$/, "") + "?call=incoming&caller=Lena#chats");
  await page.getByRole("alertdialog").waitFor();
  caption("An incoming call: Decline or Accept");
  await pause(page, 1800);
  await checkpoint?.("incoming");
  await page.getByRole("button", { name: "Accept call from Lena" }).click();
  await pause(page, 2600);
}
