/**
 * Profile verification in browser tests: a synthetic person. `installSyntheticFace` replaces
 * the camera with a canvas stream showing a simple drawn head (for real video in proof
 * recordings) and the YuNet tracker with five landmarks projected from a synthetic 3D face
 * at the pose the test sets. No real face is used anywhere.
 *
 * `followPrompts` plays the person: it moves the head around during the warm-up, then reads
 * each on-screen prompt and turns that way, like someone following the instructions.
 */
import { expect, type Page } from '@playwright/test';

export type Head = { yaw: number; pitch: number; faces: number; brightness: number };

export type Swap = 'same' | 'different' | 'unsure' | 'real';
export async function installSyntheticFace(page: Page, options: { match?: 'match' | 'no_match' | 'inconsistent' | 'real'; camera?: 'ok' | 'denied'; photo?: { x: number; y: number; scale: number }; swap?: Swap } = {}) {
  await page.addInitScript(({ match, camera, photo, swap }) => {
    const head: Head = { yaw: 0, pitch: 0, faces: 1, brightness: 130 };
    const w = window as unknown as { __head: Head; __socialhubVerification: unknown };
    w.__head = head;
    // Synthetic 3D face (eye-distance units): eyes, nose tip, mouth corners; see tests/unit/verification.spec.ts.
    const project = (yawDeg: number, pitchDeg: number, cx: number, cy: number, scale: number) => {
      const pts = [[-0.5, 0, 0], [0.5, 0, 0], [0, 0.55, 0.55], [-0.4, 1.1, 0.1], [0.4, 1.1, 0.1]];
      const ry = (yawDeg * Math.PI) / 180, rx = (pitchDeg * Math.PI) / 180;
      return pts.map(([x, y, z]) => {
        const x1 = x * Math.cos(ry) + z * Math.sin(ry), z1 = -x * Math.sin(ry) + z * Math.cos(ry);
        const y2 = y * Math.cos(rx) - z1 * Math.sin(rx);
        return { x: cx + x1 * scale, y: cy + y2 * scale };
      });
    };
    w.__socialhubVerification = {
      match: match === 'real' ? undefined : match,
      // A replaced private picture compared with the verified one (real: the WASM models).
      photo: swap === 'real' ? undefined : swap,
      tracker: {
        video: () => ({
          faces: w.__head.faces,
          landmarks: w.__head.faces === 1 ? project(w.__head.yaw, w.__head.pitch, 320, 200, 90) : undefined,
          brightness: w.__head.brightness,
          width: 640,
          height: 480,
        }),
        image: () => ({ faces: 1, landmarks: project(0, 0, photo.x, photo.y, photo.scale), brightness: 130, width: 800, height: 1000 }),
      },
    };
    // The camera: a drawn head on a canvas that follows the pose (raw, unmirrored image).
    const fake = async () => {
      if (camera === 'denied') throw new DOMException('Permission denied', 'NotAllowedError');
      const canvas = document.createElement('canvas');
      canvas.width = 640;
      canvas.height = 480;
      const g = canvas.getContext('2d')!;
      const draw = () => {
        const h = w.__head;
        g.fillStyle = '#2f3b4a';
        g.fillRect(0, 0, 640, 480);
        if (h.faces > 0) {
          const dx = Math.sin((h.yaw * Math.PI) / 180) * 70, dy = -Math.sin((h.pitch * Math.PI) / 180) * 60;
          g.fillStyle = '#d9a877';
          g.beginPath(); g.ellipse(320, 230, 120, 155, 0, 0, Math.PI * 2); g.fill();
          g.fillStyle = '#3a2a20';
          for (const ex of [-45, 45]) { g.beginPath(); g.ellipse(320 + ex + dx * 0.6, 200 + dy * 0.6, 14, 9, 0, 0, Math.PI * 2); g.fill(); }
          g.fillStyle = '#c18a5c';
          g.beginPath(); g.ellipse(320 + dx, 250 + dy, 16, 24, 0, 0, Math.PI * 2); g.fill();
          g.strokeStyle = '#8a4b3a'; g.lineWidth = 6;
          g.beginPath(); g.arc(320 + dx * 0.7, 300 + dy * 0.7, 40, 0.15 * Math.PI, 0.85 * Math.PI); g.stroke();
          if (h.faces > 1) { g.fillStyle = '#b98a66'; g.beginPath(); g.ellipse(560, 140, 60, 80, 0, 0, Math.PI * 2); g.fill(); }
        }
        requestAnimationFrame(draw);
      };
      draw();
      return canvas.captureStream(30);
    };
    if (navigator.mediaDevices) navigator.mediaDevices.getUserMedia = fake;
    else Object.defineProperty(navigator, 'mediaDevices', { configurable: true, value: { getUserMedia: fake } });
  }, { match: options.match ?? 'match', camera: options.camera ?? 'ok', photo: options.photo ?? { x: 400, y: 400, scale: 160 }, swap: options.swap ?? 'real' });
}

/** What the next replaced private picture compares as (`installSyntheticFace` must have run). */
export async function setSwap(page: Page, swap: Swap) {
  await page.evaluate((s) => {
    const hooks = (window as unknown as { __socialhubVerification: { photo?: string } }).__socialhubVerification;
    hooks.photo = s === 'real' ? undefined : s;
  }, swap);
}

export async function setHead(page: Page, head: Partial<Head>) {
  await page.evaluate((h) => Object.assign((window as unknown as { __head: Head }).__head, h), head);
}

const POSES: Record<string, Partial<Head>> = {
  'Turn your head to your left': { yaw: 28, pitch: 0 },
  'Turn your head to your right': { yaw: -28, pitch: 0 },
  'Look up': { yaw: 0, pitch: 24 },
  'Look down': { yaw: 0, pitch: -24 },
};

/** Move around for the warm-up, then follow every prompt until the camera step ends. */
export async function followPrompts(page: Page, options: { wrongFirst?: boolean } = {}) {
  const dialog = page.getByRole('dialog', { name: /Face check|Verify|verified|Not verified|No match|Comparing/ });
  await expect(page.locator('.verify-flow[data-step="camera"]')).toBeVisible({ timeout: 15_000 });
  const say = page.locator('.verify-say');
  // Warm-up: a slow circle with the nose.
  for (const p of [{ yaw: 0, pitch: 0 }, { yaw: 16, pitch: 0 }, { yaw: 8, pitch: 12 }, { yaw: -16, pitch: 0 }, { yaw: -8, pitch: -12 }, { yaw: 0, pitch: 0 }]) {
    await setHead(page, p);
    await page.waitForTimeout(350);
  }
  let wrong = options.wrongFirst;
  for (let i = 0; i < 60; i++) {
    if ((await page.locator('.verify-flow').getAttribute('data-step')) !== 'camera') return dialog;
    const text = (await say.textContent({ timeout: 500 }).catch(() => ''))?.trim() ?? '';
    const pose = POSES[text];
    if (pose) {
      const turn = wrong ? { yaw: -(pose.yaw ?? 0), pitch: -(pose.pitch ?? 0) } : pose;
      wrong = false;
      await setHead(page, turn);
      await page.waitForTimeout(450);
      await setHead(page, { yaw: 0, pitch: 0 });
    } else if (text.startsWith('Move your head')) {
      await setHead(page, { yaw: 16, pitch: 10 });
      await page.waitForTimeout(250);
      await setHead(page, { yaw: -16, pitch: -10 });
    } else {
      await setHead(page, { yaw: 0, pitch: 0 });
    }
    await page.waitForTimeout(200);
  }
  return dialog;
}
