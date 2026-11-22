// Fake camera input for Chromium: a Y4M video showing QR codes, generated in pure JS (no ffmpeg).
// Used by the quick-add Playwright flows and scripts/proof-quick-add.mjs.
import { mkdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import QRCode from 'qrcode';

const WIDTH = 640, HEIGHT = 480;

function qrFrame(text) {
  const scale = 8, quiet = 4;
  const qr = QRCode.create(text, { errorCorrectionLevel: 'M' });
  const size = qr.modules.size;
  const side = (size + quiet * 2) * scale;
  const left = Math.floor((WIDTH - side) / 2), top = Math.floor((HEIGHT - side) / 2);
  const luma = Buffer.alloc(WIDTH * HEIGHT, 90); // grey surroundings, like a real scene
  for (let y = 0; y < side; y++)
    for (let x = 0; x < side; x++) {
      const row = Math.floor(y / scale) - quiet, col = Math.floor(x / scale) - quiet;
      const dark = row >= 0 && col >= 0 && row < size && col < size && qr.modules.get(row, col);
      luma[(top + y) * WIDTH + left + x] = dark ? 16 : 235;
    }
  const chroma = Buffer.alloc((WIDTH / 2) * (HEIGHT / 2) * 2, 128);
  return Buffer.concat([Buffer.from('FRAME\n'), luma, chroma]);
}

/** Write a 640×480 Y4M video showing each text as a QR code for one second in turn; returns its path. */
export function fakeCameraFile(name, ...texts) {
  const frames = texts.map((text) => Buffer.concat(Array(10).fill(qrFrame(text))));
  const dir = join(tmpdir(), 'socialhub-fake-camera');
  mkdirSync(dir, { recursive: true });
  const file = join(dir, `${name}.y4m`);
  writeFileSync(file, Buffer.concat([Buffer.from(`YUV4MPEG2 W${WIDTH} H${HEIGHT} F10:1 Ip A1:1 C420jpeg\n`), ...frames]));
  return file;
}

/** Chromium launch flags that play `file` as the camera (needs the full Chromium build, not the headless shell). */
export const fakeCameraArgs = (file) => ['--use-fake-device-for-media-stream', `--use-file-for-fake-video-capture=${file}`];
