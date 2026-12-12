/**
 * Call vs voice-message transcription of the same audio, with the real Whistle model (web), in E2B:
 * `scripts/e2b.sh transcription-quality` builds the WASM, fetches the pinned model and a synthetic
 * speech clip (never committed), and runs this spec. The clip is repeated with pauses into a
 * longer stretch of talk; it is transcribed (1) as a voice message file and (2) as a call: played
 * into a WebRTC connection (Opus, like a real call) and transcribed from the received stream by
 * `BrowserCallTranscriber`, once with the call settings and once with the old short pieces. The
 * call must match the voice message closely and not be worse than the old cut. Apple's
 * counterpart is SocialHubKit CallSpeechTapeTests (the same audio reaches the same model).
 */
import { readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';

const clipFile = process.env.SOCIALHUB_PROOF_SPEECH;

/** Word error rate of `hyp` against `ref` (lower-case words, punctuation removed). */
function wer(ref: string, hyp: string) {
  const words = (s: string) => s.toLowerCase().replace(/[^\p{L}\p{N}' ]+/gu, ' ').split(/\s+/).filter(Boolean);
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
  const clip = readFileSync(clipFile!).toString('base64');
  await page.goto('/');
  const result = await page.evaluate(async ({ clip, repeats }) => {
    // The app's own modules, served by the Vite dev server (paths built at run time).
    const lib = '/src/lib/';
    const { roughTranscript } = await import(lib + 'whistle/engine.ts');
    const { BrowserCallTranscriber, CALL_PIECES } = await import(lib + 'calls/call-transcriber.ts');
    const context = new AudioContext();
    await context.resume();
    const bytes = Uint8Array.from(atob(clip), (c) => c.charCodeAt(0));
    const decoded = await context.decodeAudioData(bytes.buffer);
    // A longer stretch of talk: the clip `repeats` times with a 1.2 s pause after each.
    const gap = Math.round(context.sampleRate * 1.2);
    const talk = context.createBuffer(1, (decoded.length + gap) * repeats, context.sampleRate);
    for (let i = 0; i < repeats; i++) talk.getChannelData(0).set(decoded.getChannelData(0), i * (decoded.length + gap));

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
  }, { clip, repeats: 4 });

  const nowWer = wer(result.voice, result.now.text);
  const beforeWer = wer(result.voice, result.before.text);
  const report = { ...result, werCallVsVoiceMessage: nowWer, werOldCutVsVoiceMessage: beforeWer };
  console.log(`call transcription quality: ${JSON.stringify(report)}`);
  await info.attach('call-transcription-quality.json', { body: JSON.stringify(report, null, 2), contentType: 'application/json' });
  expect(result.voice.split(/\s+/).length).toBeGreaterThan(20);
  expect(result.now.failed).toBe(false);
  expect(nowWer).toBeLessThanOrEqual(0.15);
  expect(nowWer).toBeLessThanOrEqual(beforeWer + 0.02);
});
