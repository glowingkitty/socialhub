/**
 * Call tones made in code with Web Audio (no audio files, docs/reports/media-inventory.md):
 * the incoming ring (two short chords, repeated) and the quieter ringback while calling.
 * Browsers only play sound after the person has interacted with the page; until then an
 * incoming call shows its sheet and the notification without sound.
 */
let context: AudioContext | null = null;
let timer: ReturnType<typeof setInterval> | undefined;
let playing: "ring" | "ringback" | null = null;

function audio(): AudioContext | null {
  try {
    context ??= new AudioContext();
    if (context.state === "suspended") void context.resume().catch(() => {});
    return context;
  } catch {
    return null;
  }
}
function tone(frequencies: number[], start: number, length: number, volume: number) {
  const ctx = audio();
  if (!ctx) return;
  const gain = ctx.createGain();
  gain.gain.setValueAtTime(0, ctx.currentTime + start);
  gain.gain.linearRampToValueAtTime(volume, ctx.currentTime + start + 0.02);
  gain.gain.setValueAtTime(volume, ctx.currentTime + start + length - 0.05);
  gain.gain.linearRampToValueAtTime(0, ctx.currentTime + start + length);
  gain.connect(ctx.destination);
  for (const f of frequencies) {
    const osc = ctx.createOscillator();
    osc.type = "sine";
    osc.frequency.value = f;
    osc.connect(gain);
    osc.start(ctx.currentTime + start);
    osc.stop(ctx.currentTime + start + length);
  }
}
function pattern(kind: "ring" | "ringback") {
  if (kind === "ring") {
    tone([659, 880], 0, 0.35, 0.18);
    tone([659, 988], 0.45, 0.35, 0.18);
  } else {
    tone([440, 480], 0, 1.2, 0.05);
  }
}
export function startTone(kind: "ring" | "ringback") {
  if (playing === kind) return;
  stopTone();
  playing = kind;
  pattern(kind);
  timer = setInterval(() => pattern(kind), kind === "ring" ? 2200 : 4000);
}
export function stopTone() {
  playing = null;
  if (timer) clearInterval(timer);
  timer = undefined;
}
/** A short falling tone when a call ends. */
export function endTone() {
  stopTone();
  tone([480], 0, 0.15, 0.08);
  tone([380], 0.18, 0.2, 0.08);
}
