import { spawnSync } from "node:child_process";

const rate = 16_000;

// Headless Chromium has no installed speech voice on the proof host. Supply spoken fixture audio
// and report its boundaries from the same audio element that plays it.
function speechFixture(sentence) {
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

export async function installSpeechFixture(page, sentences) {
  const fixtures = Object.fromEntries(sentences.map((sentence) => [sentence, speechFixture(sentence)]));
  await page.addInitScript((fixtures) => {
    const synth = window.speechSynthesis;
    Object.defineProperty(SpeechSynthesisUtterance.prototype, "voice", { writable: true, configurable: true });
    synth.getVoices = () => [{ voiceURI: "fixture", localService: true, default: true, lang: "en-US" }];
    let active;
    synth.pause = () => active?.pause();
    synth.resume = () => { if (active && !active.ended) void active.play(); };
    synth.cancel = () => { active?.pause(); active?.remove(); active = undefined; };
    synth.speak = (utterance) => {
      const { audio, boundaries } = fixtures[utterance.text];
      const element = document.createElement("audio");
      element.dataset.proofSpeech = "";
      element.src = audio;
      active = element;
      document.body.append(element);
      let word = 0;
      function frame() {
        while (word < boundaries.length && element.currentTime >= boundaries[word].time) {
          utterance.onboundary?.({ charIndex: boundaries[word++].offset });
        }
        if (!element.ended && active === element) requestAnimationFrame(frame);
      }
      element.addEventListener("playing", frame, { once: true });
      element.addEventListener("ended", () => utterance.onend?.());
      void element.play();
    };
  }, fixtures);
}

export default async function (page, { device, caption, checkpoint, armWebAudio }) {
  const current = new URL(page.url());
  const url = new URL("/dev/preview/pages/ChatsPage?chrome=0&variant=readAloud", current);
  url.searchParams.set("theme", current.searchParams.get("theme") ?? "light");
  await installSpeechFixture(page, ["Bring the soldering iron.", "I’ll set up the tables."]);
  await page.goto(url.href);
  const pill = page.getByRole("button", { name: "Speak new messages" });
  await pill.waitFor();
  await checkpoint("unread-pill");
  const first = page.locator('[data-message-id="speak-first"]');
  const speak = page.getByRole("button", { name: "Speak message", exact: true });
  caption("The message menu holds Speak message. The text bubble keeps its timestamp.");
  if (device === "phone") {
    const hit = await first.locator(".bubble").boundingBox();
    const client = await page.context().newCDPSession(page);
    const point = { x: hit.x + hit.width / 2, y: hit.y + hit.height / 2 };
    await client.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [point] });
    await speak.waitFor();
    await client.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await client.detach();
  } else {
    await first.locator(".bubble").click({ button: "right" });
  }
  await speak.waitFor();
  await checkpoint("message-menu");
  await speak.press("Escape");
  await speak.waitFor({ state: "hidden" });

  const finishAudio = await armWebAudio();
  await page.evaluate(() => {
    let context;
    const routed = new WeakSet();
    document.addEventListener("playing", (event) => {
      const element = event.target;
      if (!(element instanceof HTMLAudioElement) || !element.matches("[data-proof-speech], [data-voice-player]") || routed.has(element)) return;
      context ??= new AudioContext();
      void context.resume();
      context.createMediaElementSource(element).connect(context.destination);
      routed.add(element);
    }, true);
  });
  caption("Speak new messages starts the unread queue.");
  await pill.click();
  await first.locator("[data-spoken]").first().waitFor();
  await checkpoint("speech-highlight");
  await page.locator('[data-message-id="speak-audio"][aria-current="true"]').waitFor();
  caption("The queue plays the original voice message between the two spoken texts.");
  await checkpoint("original-voice");
  const last = page.locator('[data-message-id="speak-last"][aria-current="true"]');
  await last.locator("[data-spoken]").first().waitFor();
  await last.waitFor({ state: "hidden" });
  await pill.waitFor({ state: "hidden" });
  caption("Playback ends after the last unread message.");
  await checkpoint("queue-complete");
  await finishAudio();
}
