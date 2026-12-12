/**
 * Call vs voice-message transcription of the same audio, with the real Whistle model (web), in E2B:
 * `scripts/e2b.sh transcription-quality` builds the WASM, fetches the pinned model and two synthetic
 * speech clips in different voices (never committed), and runs this spec. The clips alternate
 * with pauses into a longer stretch of talk; it is transcribed (1) as a voice message file and (2) as a call: played
 * into a WebRTC connection (Opus, like a real call) and transcribed from the received stream by
 * `BrowserCallTranscriber`, with the call settings (and, for the report only, the old short
 * pieces). Scored against what the clips say, the call must be about as good as the voice message. Apple's
 * counterpart is SocialHubKit CallSpeechTapeTests (the same audio reaches the same model).
 */
import { readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';

const clipFile = process.env.SOCIALHUB_PROOF_SPEECH;
const clipFile2 = process.env.SOCIALHUB_PROOF_SPEECH_2 ?? clipFile;
// A pass must be a real pass: no retry.
test.describe.configure({ retries: 0 });

/** What the two pinned clips say (whistle-rust test data: en_samantha, en_daniel). */
const SPOKEN = ['Make the cube 20 mm wide and round the top edges.', 'Please export the bracket as an STL file for printing.'];

/** Lower-case words without punctuation; "millimeters"/"twenty" count as "mm"/"20". */
function words(s: string) {
  const same: Record<string, string> = { millimeters: 'mm', millimetres: 'mm', millimeter: 'mm', twenty: '20' };
  return s.toLowerCase().replace(/[^\p{L}\p{N}' ]+/gu, ' ').split(/\s+/).filter(Boolean).map((w) => same[w] ?? w);
}
/** Word error rate of `hyp` against `ref`. */
function wer(ref: string, hyp: string) {
  const r = words(ref), h = words(hyp);
  const d = Array.from({ length: r.length + 1 }, (_, i) => [i, ...Array(h.length).fill(0)]);
  for (let j = 1; j <= h.length; j++) d[0][j] = j;
  for (let i = 1; i <= r.length; i++) {
    for (let j = 1; j <= h.length; j++) {
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (r[i - 1] === h[j - 1] ? 0 : 1));
    }
  }
  return r.length ? d[r.length][h.length] / r.length : h.length ? 1 : 0;
}

test('a call is transcribed as well as a voice message of the same audio', async ({ page }, info) => {
  test.skip(!clipFile, 'Needs the real Whistle WASM, model and speech clip: scripts/e2b.sh transcription-quality');
  test.setTimeout(300_000);
  const clips = [clipFile!, clipFile2!].map((file) => readFileSync(file).toString('base64'));
  await page.goto('/');
  const result = await page.evaluate(async ({ clips, repeats }) => {
    // The app's own modules, served by the Vite dev server (paths built at run time).
    const lib = '/src/lib/';
    const { roughTranscript } = await import(lib + 'whistle/engine.ts');
    const { BrowserCallTranscriber, CALL_PIECES } = await import(lib + 'calls/call-transcriber.ts');
    const context = new AudioContext();
    await context.resume();
    const voices = await Promise.all(clips.map(async (clip) => context.decodeAudioData(Uint8Array.from(atob(clip), (c) => c.charCodeAt(0)).buffer)));
    // A longer stretch of talk: the voices take turns `repeats` times, with pauses of 0.9–1.5 s.
    const turns = Array.from({ length: repeats * voices.length }, (_, i) => voices[i % voices.length]);
    const gaps = turns.map((_, i) => Math.round(context.sampleRate * (0.9 + (i % 3) * 0.3)));
    const talk = context.createBuffer(1, turns.reduce((n, t, i) => n + t.length + gaps[i], 0), context.sampleRate);
    let at = 0;
    turns.forEach((turn, i) => { talk.getChannelData(0).set(turn.getChannelData(0), at); at += turn.length + gaps[i]; });

    // (1) The voice message: the same audio as a WAV file.
    const pcm = talk.getChannelData(0);
    const wav = new DataView(new ArrayBuffer(44 + pcm.length * 2));
    const text = (o: number, s: string) => [...s].forEach((ch, i) => wav.setUint8(o + i, ch.charCodeAt(0)));
    text(0, 'RIFF'); wav.setUint32(4, 36 + pcm.length * 2, true); text(8, 'WAVE'); text(12, 'fmt ');
    wav.setUint32(16, 16, true); wav.setUint16(20, 1, true); wav.setUint16(22, 1, true);
    wav.setUint32(24, talk.sampleRate, true); wav.setUint32(28, talk.sampleRate * 2, true);
    wav.setUint16(32, 2, true); wav.setUint16(34, 16, true); text(36, 'data'); wav.setUint32(40, pcm.length * 2, true);
    pcm.forEach((v, i) => wav.setInt16(44 + i * 2, Math.max(-1, Math.min(1, v)) * 32767, true));
    const voice = await roughTranscript(new Blob([wav.buffer], { type: 'audio/wav' }), navigator.language);

    // (2) The call: through a WebRTC connection on this page, transcribed from the received stream.
    async function call(settings: { minSeconds: number; maxSeconds: number; quietSeconds: number; voiceRms: number }) {
      const send = new RTCPeerConnection(), receive = new RTCPeerConnection();
      send.onicecandidate = (e) => { if (e.candidate) void receive.addIceCandidate(e.candidate); };
      receive.onicecandidate = (e) => { if (e.candidate) void send.addIceCandidate(e.candidate); };
      const out = context.createMediaStreamDestination();
      send.addTrack(out.stream.getAudioTracks()[0], out.stream);
      const arrived = new Promise<MediaStream>((resolve) => { receive.ontrack = (e) => resolve(e.streams[0] ?? new MediaStream([e.track])); });
      await send.setLocalDescription(await send.createOffer());
      await receive.setRemoteDescription(send.localDescription!);
      await receive.setLocalDescription(await receive.createAnswer());
      await send.setRemoteDescription(receive.localDescription!);
      const stream = await arrived;
      // Chromium only lets a received WebRTC stream into Web Audio while a media element plays it.
      const sink = new Audio();
      sink.srcObject = stream;
      sink.muted = true;
      await sink.play().catch(() => {});
      const transcriber = new BrowserCallTranscriber(settings, navigator.language);
      await transcriber.start([{ speaker: 'peer', stream }]);
      await new Promise((r) => setTimeout(r, 500));
      const source = context.createBufferSource();
      source.buffer = talk;
      source.connect(out);
      source.start();
      await new Promise((r) => setTimeout(r, talk.duration * 1000 + 2000));
      const heard = await transcriber.stop();
      send.close(); receive.close(); sink.srcObject = null;
      type Heard = { text: string; start: number };
      return { text: (heard as Heard[]).sort((a, b) => a.start - b.start).map((h) => h.text).join(' '), failed: transcriber.failed as boolean };
    }
    const now = await call(CALL_PIECES);
    const before = await call({ minSeconds: 1.2, maxSeconds: 14, quietSeconds: 0.5, voiceRms: 0.012 });
    return { seconds: talk.duration, voice: voice.text, now, before };
  }, { clips, repeats: 3 });

  // Scored against what was said (the voice message's own transcript has its errors too).
  const truth = Array.from({ length: 3 }, () => SPOKEN.join(' ')).join(' ');
  const report = {
    ...result,
    werVoiceMessage: wer(truth, result.voice),
    werCall: wer(truth, result.now.text),
    werOldShortPieces: wer(truth, result.before.text),
  };
  console.log(`call transcription quality: ${JSON.stringify(report)}`);
  await info.attach('call-transcription-quality.json', { body: JSON.stringify(report, null, 2), contentType: 'application/json' });
  expect(words(result.voice).length).toBeGreaterThan(40);
  expect(result.now.failed).toBe(false);
  // The call is about as good as a voice message of the same audio.
  expect(report.werCall).toBeLessThanOrEqual(Math.max(0.12, report.werVoiceMessage + 0.08));
});
