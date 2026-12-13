// Proof steps for Marco's call UI feedback (13 Dec 2026; docs/specs/calls.md "A running call"):
// the minimised call in its chat is one round green button with a pulsing ring and the time below
// (no end button, "…" and the name keep their room); returning to the call drops the keyboard;
// a video call without the other side's picture shows their photo above the controls.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const callButton = page.getByRole("button", { name: "Call Lena" });
  if (!(await callButton.waitFor({ timeout: 2000 }).then(() => true, () => false))) {
    await page.getByRole("button", { name: /^Open conversation with Lena(,|$)/ }).first().click();
  }
  await page.getByRole("log", { name: "Messages" }).waitFor();
  const notNow = page.getByRole("button", { name: "Not now", exact: true }).first();
  if (await notNow.waitFor({ timeout: 2500 }).then(() => true, () => false)) await notNow.click();
  const screen = page.getByRole("dialog", { name: "Call with Lena" });

  caption("A voice call with Lena");
  await page.getByRole("button", { name: "Call Lena" }).click();
  await screen.getByRole("status").filter({ hasText: /^0:\d\d/ }).waitFor({ timeout: 15_000 });
  await pause(page, 1200);
  caption("Minimised: one round green button in the call button's place, the time below it");
  await screen.getByRole("button", { name: "Minimise call" }).click();
  await page.getByRole("group", { name: "Call with Lena" }).waitFor();
  await pause(page, 2500);
  await checkpoint?.("header-button");
  caption("Typing in the chat during the call");
  const composer = page.getByRole("textbox", { name: "Message", exact: true });
  await composer.click();
  await composer.pressSequentially("See you at nine", { delay: 40 });
  await pause(page, 800);
  caption("Back to the call: the keyboard goes away");
  await page.getByRole("button", { name: /^Return to the call/ }).click();
  await screen.waitFor();
  await pause(page, 1500);
  await checkpoint?.("back-in-call");
  caption("Camera on, Lena's camera off: her photo sits above the controls");
  await screen.getByRole("button", { name: "Turn camera on" }).click();
  await screen.locator(".call-centre-avatar").waitFor();
  await pause(page, 2500);
  await checkpoint?.("video-photo");
  await screen.getByRole("button", { name: "End call" }).click();
  caption("Call ended: the screen closes by itself");
  await pause(page, 2500);
}
