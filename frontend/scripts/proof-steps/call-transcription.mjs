// Call transcription with everyone's consent and an AI summary (docs/specs/voice-transcription.md
// "D. Calls", "Which device transcribes", "Summaries"): Lena's (simulated) app asks, this browser
// allows, one device transcribes the whole call (Lena's app, elected for Apple Intelligence), the
// toggle glows for everyone, a stop keeps the section, asking again makes a second one, and after
// the call one continuous transcript and the AI summary (with the sparkle) are in the chat. A call nobody in it
// can transcribe shows the toggle greyed out; a tap explains it, with a link to the app.
//   node frontend/scripts/proof-capture.mjs --name call-transcription --hash chats \
//     --steps frontend/scripts/proof-steps/call-transcription.mjs
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const base = page.url().replace(/[?#].*$/, "");
  // A call where nobody has asked yet (the component preview): the greyed-out toggle explains.
  await page.goto(base.replace(/\/$/, "") + "/dev/preview/CallScreen?chrome=0&variant=active");
  const call = page.getByRole("dialog", { name: "Call with Lena" });
  await call.locator(".call-transcribe").waitFor();
  caption("Nobody in this call can transcribe: Transcribe is greyed out");
  await pause(page, 900);
  await checkpoint?.("web-start-disabled");
  await call.locator(".call-transcribe").click();
  await call.locator("#call-transcribe-note").waitFor();
  caption("A tap says why and links to the app");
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
  caption("Everyone allowed: one device transcribes all of it (Lena’s, with Apple Intelligence)");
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
  const item = log.locator(".call-transcript:not(.call-summary)").last();
  await item.waitFor();
  await item.scrollIntoViewIfNeeded();
  caption("After the call: one transcript with times, pictures and names, end-to-end encrypted");
  await pause(page, 600);
  await pause(page, 1200);
  await checkpoint?.("transcript-collapsed");
  await item.locator(".call-transcript-toggle").click();
  caption("Expanded: the whole transcript, and Download makes a text file on this device");
  await pause(page, 900);
  await item.scrollIntoViewIfNeeded();
  await checkpoint?.("transcript");
  const summary = log.locator(".call-summary").last();
  await summary.waitFor();
  await summary.scrollIntoViewIfNeeded();
  caption("Lena’s device made the AI summary on device: it arrives encrypted, with the sparkle");
  await pause(page, 1800);
  await checkpoint?.("summary");
}
