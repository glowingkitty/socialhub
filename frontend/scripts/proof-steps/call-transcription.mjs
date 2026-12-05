// Call transcription with everyone's consent (docs/specs/voice-transcription.md "D. Calls"):
// Lena's (simulated) app asks, this browser allows, the toggle glows for everyone, a stop keeps
// the section, asking again makes a second one, and after the call both sections are in the chat.
// The web cannot start it itself: the toggle is greyed out and a tap explains it, with a link to the app.
//   node frontend/scripts/proof-capture.mjs --name call-transcription --hash chats \
//     --steps frontend/scripts/proof-steps/call-transcription.mjs
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const base = page.url().replace(/[?#].*$/, "");
  // A call where nobody has asked yet (the component preview): the greyed-out toggle explains.
  await page.goto(base.replace(/\/$/, "") + "/dev/preview/CallScreen?chrome=0&variant=active");
  const call = page.getByRole("dialog", { name: "Call with Lena" });
  await call.locator(".call-transcribe").waitFor();
  caption("The web shows Transcribe greyed out: transcription runs only in the app");
  await pause(page, 900);
  await checkpoint?.("web-start-disabled");
  await call.locator(".call-transcribe").click();
  await call.locator("#call-transcribe-note").waitFor();
  caption("A tap says why and links to the app; this browser can still allow");
  await pause(page, 1800);
  await checkpoint?.("web-explains");
  await page.goto(base + "?call=incoming&caller=Lena&transcribe=2#chats");
  await page.getByRole("alertdialog").waitFor();
  await page.getByRole("button", { name: "Accept call from Lena" }).click();
  const screen = page.getByRole("dialog", { name: "Call with Lena" });
  await screen.locator(".call-status").filter({ hasText: /^0:0\d$/ }).waitFor({ timeout: 10_000 });
  caption("In a call, Lena's app asks to transcribe");
  const prompt = screen.getByRole("alertdialog", { name: "Allow this call to be transcribed on device?" });
  await prompt.waitFor({ timeout: 8000 });
  caption("Lena turns it on in her app: everyone else is asked first");
  await pause(page, 1600);
  await checkpoint?.("asked");
  await prompt.getByRole("button", { name: "Allow" }).click();
  caption("Everyone allowed: it runs on Lena’s device, the toggle glows for both");
  await pause(page, 3400);
  await checkpoint?.("active");
  await screen.getByRole("button", { name: "Stop transcription" }).click();
  caption("Anyone can stop it at once; what was transcribed is kept");
  await pause(page, 900);
  await checkpoint?.("stopped");
  await prompt.waitFor({ timeout: 8000 });
  caption("Turning it on again asks everyone again: a new section");
  await pause(page, 1200);
  await prompt.getByRole("button", { name: "Allow" }).click();
  await pause(page, 2400);
  await screen.getByRole("button", { name: "End call" }).click();
  await screen.getByRole("button", { name: "Close" }).click();
  const log = page.getByRole("log", { name: "Messages" });
  if (!(await log.isVisible().catch(() => false))) {
    await page.getByRole("button", { name: /^Open conversation with Lena(,|$)/ }).first().click();
  }
  const item = log.locator(".call-transcript").last();
  await item.waitFor();
  await item.scrollIntoViewIfNeeded();
  caption("After the call: both sections in the chat, end-to-end encrypted");
  await pause(page, 1200);
  await item.locator("summary").first().click();
  await pause(page, 600);
  await item.scrollIntoViewIfNeeded();
  await checkpoint?.("transcript");
  await pause(page, 1600);
}
