/**
 * Voice pauses shortened before sending, with the real detector (Silero VAD WASM and the pinned
 * model) in the browser: `scripts/e2b.sh vad` builds the WASM, fetches the model and two synthetic
 * speech clips (never committed) and runs this spec. Each recording is mixed here from those clips
 * over continuous background noise (pink noise, mains hum, a fan's whine) with long stretches in
 * which nobody speaks, then goes through the same `shortenVoice` the composer uses: detection in
 * the worker, the cut and the browser's own encoder. Rust counterpart: crates/socialhub-vad/tests.
 */
import { readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';

const clipFile = process.env.SOCIALHUB_PROOF_SPEECH;
const clipFile2 = process.env.SOCIALHUB_PROOF_SPEECH_2 ?? clipFile;
test.describe.configure({ retries: 0 });

type Layout = (number | 'a' | 'b')[];
type Outcome = { from: number; to: number; cuts: [number, number][]; clips: [number, number][]; decoded: number; noiseRms: number } | null;

async function shorten(page: import('@playwright/test').Page, layout: Layout, noise: number): Promise<Outcome> {
  const clips = [clipFile!, clipFile2!].map((file) => readFileSync(file).toString('base64'));
  return page.evaluate(async ({ clips, layout, noise }) => {
    const lib = '/src/lib/';
    const { shortenVoice } = await import(lib + 'voice-pauses.ts');
    const { postAudioWav } = await import(lib + 'post-audio.ts');
    const rate = 16_000;
    const decode = async (clip: string) => {
      const context = new OfflineAudioContext(1, 1, rate);
      return (await context.decodeAudioData(Uint8Array.from(atob(clip), (c) => c.charCodeAt(0)).buffer)).getChannelData(0);
    };
    const voices = { a: await decode(clips[0]), b: await decode(clips[1]) };
    const parts = layout.map((part) => typeof part === 'number' ? new Float32Array(Math.round(part * rate)) : voices[part]);
    const pcm = new Float32Array(parts.reduce((n, p) => n + p.length, 0));
    const placed: [number, number][] = [];
    let at = 0;
    parts.forEach((part, i) => {
      pcm.set(part, at);
      if (typeof layout[i] !== 'number') placed.push([at / rate, (at + part.length) / rate]);
      at += part.length;
    });
    // Background noise over everything: what a phone hears in a room.
    let seed = 0x5eedcafe, p0 = 0, p1 = 0, p2 = 0, squares = 0;
    for (let i = 0; i < pcm.length; i++) {
      seed ^= seed << 13; seed ^= seed >>> 17; seed ^= seed << 5;
      const white = ((seed >>> 0) / 4294967296) * 2 - 1;
      p0 = 0.997 * p0 + 0.029 * white; p1 = 0.985 * p1 + 0.032 * white; p2 = 0.95 * p2 + 0.048 * white;
      const t = i / rate;
      const n = noise * (4 * (p0 + p1 + p2) + 0.3 * white + 0.25 * Math.sin(2 * Math.PI * 50 * t)
        + 0.1 * Math.sin(2 * Math.PI * 150 * t) + 0.05 * Math.sin(2 * Math.PI * 1210 * t));
      if (i < rate * 0.5) squares += n * n;
      pcm[i] += n;
    }
    const { file, duration } = postAudioWav(pcm);
    const result = await shortenVoice({ id: 'q', kind: 'audio', file, filename: 'Voice message.wav', mime: 'audio/wav', size: file.size, duration });
    if (!result) return null;
    const decoded = await new OfflineAudioContext(1, 1, 48_000).decodeAudioData(await result.prepared.file.arrayBuffer());
    return { from: result.from, to: result.to, cuts: result.cuts.map(([s, e]: [number, number]) => [s, e] as [number, number]), clips: placed,
      decoded: decoded.duration, noiseRms: Math.sqrt(squares / (rate * 0.5)) };
  }, { clips, layout, noise });
}

test('long noisy stretches without speech are shortened, speech and short pauses stay', async ({ page }) => {
  test.skip(!clipFile, 'Needs the real VAD WASM, model and speech clips: scripts/e2b.sh vad');
  test.setTimeout(180_000);
  await page.goto('/');
  for (const noise of [0.01, 0.03]) {
    const out = await shorten(page, [0.8, 'a', 4, 'b', 0.9, 'a', 6, 'b', 2.5], noise);
    console.log(`noise ${noise}:`, JSON.stringify(out));
    expect(out, 'nothing was shortened').not.toBeNull();
    const { from, to, cuts, clips, decoded, noiseRms } = out!;
    expect(noiseRms, 'the noise must be far above digital silence').toBeGreaterThan(0.01);
    expect(cuts).toHaveLength(3);
    for (const [s, e] of cuts) for (const [cs, ce] of clips) expect(e <= cs || s >= ce, `cut ${s}–${e} clips speech ${cs}–${ce}`).toBe(true);
    const short = [clips[1][1], clips[2][0]];
    expect(cuts.every(([s, e]) => e <= short[0] || s >= short[1]), '0.9 s pause cut').toBe(true);
    expect(from - to).toBeGreaterThan(9);
    // The encoded file is what was promised (within one encoder frame or two).
    expect(Math.abs(decoded - to)).toBeLessThan(0.15);
  }
});

test('a recording that is only noise, or has no long pause, is sent unchanged', async ({ page }) => {
  test.skip(!clipFile, 'Needs the real VAD WASM, model and speech clips: scripts/e2b.sh vad');
  test.setTimeout(120_000);
  await page.goto('/');
  expect(await shorten(page, [12], 0.03)).toBeNull();
  expect(await shorten(page, [0.4, 'a', 0.7, 'b', 0.5], 0.02)).toBeNull();
});
