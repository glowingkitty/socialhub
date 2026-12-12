// Proof for docs/specs/calls.md "When a call can't connect": Lena answers, but the network keeps
// the call from connecting (demo `?callAnswer=unreachable`). Run with --path "/?callAnswer=unreachable".
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint, armWebAudio }) {
  const stopAudio = armWebAudio ? await armWebAudio() : null;
  await page.getByRole("button", { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  const notNow = page.getByRole("button", { name: "Not now", exact: true }).first();
  if (await notNow.waitFor({ timeout: 2500 }).then(() => true, () => false)) await notNow.click();
  caption("Calling Lena; she answers, but the connection doesn’t come through");
  await page.getByRole("button", { name: "Call Lena" }).click();
  const status = page.getByRole("dialog", { name: "Call with Lena" }).getByRole("status");
  await status.filter({ hasText: "Connecting…" }).waitFor({ timeout: 10_000 });
  await pause(page, 1500);
  await checkpoint?.("connecting");
  caption("Instead of hanging on Connecting…, the call says why in plain words");
  await status.filter({ hasText: /^Couldn’t reach the other person’s device: network/ }).waitFor({ timeout: 15_000 });
  await pause(page, 2500);
  await checkpoint?.("reason");
  caption("It stays until you close it, and you can leave a voice message");
  await pause(page, 3000);
  await page.getByRole("dialog", { name: "Call with Lena" }).getByRole("button", { name: "Close" }).click();
  await pause(page, 1200);
  caption("The chat shows the call as failed");
  await pause(page, 2000);
  await checkpoint?.("history");
  await stopAudio?.();
}
