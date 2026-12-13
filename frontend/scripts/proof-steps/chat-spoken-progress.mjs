import { spawnSync } from "node:child_process";

const sentence = "That’s everything for the workshop.";
const rate = 16_000;

// Headless Chromium has no installed speech voice on the proof host. Supply spoken fixture audio
// and report its boundaries from the same audio element that plays it.
function speechFixture() {
  const pcm = [];
  const boundaries = [];
  let bytes = 0;
  for (const word of sentence.matchAll(/\S+/gu)) {
    const source = `flite=text=${word[0].replace("’", "")}:voice=slt`;
    const speech = spawnSync("ffmpeg", ["-v", "error", "-f", "lavfi", "-i", source, "-ar", String(rate),
      "-ac", "1", "-f", "s16le", "pipe:1"]);
    if (speech.status !== 0) throw speech.error ?? new Error(speech.stderr?.toString() || "Could not generate speech fixture");
    pcm.push(speech.stdout, Buffer.alloc(rate * 2 * 0.18));
    bytes += speech.stdout.length + pcm.at(-1).length;
    boundaries.push({ time: bytes / (rate * 2), offset: word.index + word[0].length });
  }
  const wav = Buffer.alloc(44);
  wav.write("RIFF"); wav.writeUInt32LE(36 + bytes, 4); wav.write("WAVEfmt ", 8);
  wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22);
  wav.writeUInt32LE(rate, 24); wav.writeUInt32LE(rate * 2, 28); wav.writeUInt16LE(2, 32);
  wav.writeUInt16LE(16, 34); wav.write("data", 36); wav.writeUInt32LE(bytes, 40);
  return { audio: `data:audio/wav;base64,${Buffer.concat([wav, ...pcm]).toString("base64")}`, boundaries };
}

const fixture = speechFixture();

export default async function (page, { caption, checkpoint, armAudio }) {
  const current = new URL(page.url());
  const theme = current.searchParams.get("theme") ?? "light";
  const url = (path) => {
    const value = new URL(path, current);
    value.searchParams.set("theme", theme);
    return value.href;
  };

  await page.addInitScript(({ audio, boundaries }) => {
    const synth = window.speechSynthesis;
    Object.defineProperty(SpeechSynthesisUtterance.prototype, "voice", { writable: true, configurable: true });
    synth.getVoices = () => [{ localService: true, default: true, lang: "en-US" }];
    synth.speak = (utterance) => {
      const element = document.createElement("audio");
      element.dataset.proofSpeech = "";
      element.src = audio;
      document.body.append(element);
      let word = 0;
      function frame() {
        while (word < boundaries.length && element.currentTime >= boundaries[word].time) {
          utterance.onboundary?.({ charIndex: boundaries[word++].offset });
        }
        if (!element.ended) requestAnimationFrame(frame);
      }
      element.addEventListener("playing", frame, { once: true });
      element.addEventListener("ended", () => utterance.onend?.());
      void element.play();
    };
  }, fixture);
  await page.goto(url("/dev/preview/pages/ChatsPage?chrome=0&variant=unreadPlayback"));
  const text = page.locator('[data-message-id="voice-boundary"]');
  const speak = text.getByRole("button", { name: "Read aloud", exact: true });
  await speak.scrollIntoViewIfNeeded();
  await checkpoint("normal-bubble");
  const speech = await armAudio("audio[data-proof-speech]");
  caption("Read-aloud starts with muted text. The message bubble keeps its usual background.");
  await speak.click();
  await text.locator("[data-spoken]").first().waitFor();
  await checkpoint("speech-progress");
  await speak.waitFor();
  await checkpoint("speech-complete");
  await speech();

  await page.goto(url("/dev/preview/ChatFiles?chrome=0"));
  const voice = await armAudio(".cf-voice audio");
  caption("A voice transcript uses the same text-only fade as its recording plays.");
  await page.getByRole("button", { name: "Play voice message" }).click();
  const transcript = page.getByLabel("Transcript");
  await transcript.locator("[data-spoken]").first().waitFor();
  await checkpoint("voice-progress");
  await transcript.locator("[data-spoken]").filter({ hasText: "mit" }).waitFor();
  await checkpoint("voice-complete");
  await voice();
}
