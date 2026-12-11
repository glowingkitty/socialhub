// Proof: "Transcribe here" makes a rough transcript with the real Whistle WASM and model in the
// browser (Marco, 7 Dec 2026; docs/specs/voice-transcription.md "Web"). The voice message is a
// synthetic speech clip from whistle-rust's test data (macOS `say`), fetched by scripts/e2b/suite.sh
// for this run only (SOCIALHUB_PROOF_SPEECH); it is never committed.
import { readFileSync } from "node:fs";

export default async (page, { caption, checkpoint }) => {
  const clip = process.env.SOCIALHUB_PROOF_SPEECH;
  if (!clip) throw new Error("SOCIALHUB_PROOF_SPEECH: the speech clip is missing (run through scripts/e2b.sh proof)");
  await page.route("**/dev/proof-speech.wav", (route) => route.fulfill({ body: readFileSync(clip), contentType: "audio/wav" }));
  await page.goto(new URL("/dev/preview/ChatFiles?chrome=0&variant=speech", page.url()).href);
  await page.getByRole("button", { name: "Transcribe here" }).waitFor();
  await page.evaluate(() => document.fonts.ready);
  caption("No transcript yet: Transcribe here makes a rough one in this browser");
  await page.waitForTimeout(1200);
  await checkpoint("offer");
  await page.getByRole("button", { name: "Transcribe here" }).click();
  caption("Once: the 17 MB model downloads from our server and is cached; nothing leaves the device");
  await page.getByText("Rough transcript").waitFor({ timeout: 180_000 });
  caption("The rough transcript, marked; the app replaces it with its own");
  await page.waitForTimeout(1500);
  await checkpoint("rough");
  await page.getByRole("button", { name: "Play voice message" }).click();
  const spoken = page.getByLabel("Transcript").locator("mark");
  await spoken.waitFor();
  caption("The highlighted word follows the playback position.");
  await checkpoint("spoken-word");
};
