/**
 * Profile verification, the parts that run in the browser (docs/specs/profile-verification.md):
 * prompt order and timing, head pose from landmarks, the liveness state machine and alignment.
 * Every face here is a synthetic 3D point set projected by the test; no real faces.
 */
import { test, expect } from '@playwright/test';
import { poseFromLandmarks, pitchFrom, type FivePoints } from '../../src/lib/verification/pose';
import {
  DIRECTIONS, LIVENESS, directionOf, livenessProgress, makeChallenges, secureRandom, startLiveness, stepLiveness,
  type Direction, type Liveness, type Observation,
} from '../../src/lib/verification/challenge';
import { TEMPLATE, apply, similarityTransform } from '../../src/lib/verification/align';

/** A small deterministic generator (mulberry32) for repeatable "random" draws. */
function seeded(seed: number) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/**
 * A synthetic face in eye-distance units (x to the person's left as seen by the camera = image
 * right, y down, z towards the camera), turned by `yaw`° (to the person's left) and `pitch`°
 * (up), projected orthographically at `scale` px per eye distance around (cx, cy).
 */
function face(yaw = 0, pitch = 0, roll = 0, scale = 80, cx = 320, cy = 240): FivePoints {
  const pts = [[-0.5, 0, 0], [0.5, 0, 0], [0, 0.55, 0.55], [-0.4, 1.1, 0.1], [0.4, 1.1, 0.1]];
  const ry = (yaw * Math.PI) / 180, rx = (pitch * Math.PI) / 180, rz = (roll * Math.PI) / 180;
  return pts.map(([x, y, z]) => {
    // Turn (about y): to the person's left moves the front (z) towards image right (+x).
    const x1 = x * Math.cos(ry) + z * Math.sin(ry), z1 = -x * Math.sin(ry) + z * Math.cos(ry);
    // Nod (about x): looking up moves the front (z) up (−y).
    const y2 = y * Math.cos(rx) - z1 * Math.sin(rx);
    // Roll in the image plane.
    const x3 = x1 * Math.cos(rz) - y2 * Math.sin(rz), y3 = x1 * Math.sin(rz) + y2 * Math.cos(rz);
    return { x: cx + x3 * scale, y: cy + y3 * scale };
  }) as FivePoints;
}

test.describe('prompt order and timing', () => {
  test('every direction exactly once, in a random order, with random pauses in range', () => {
    const random = seeded(7);
    const orders = new Map<string, number>();
    const firsts = new Map<Direction, number>();
    for (let i = 0; i < 2400; i++) {
      const c = makeChallenges(random);
      expect(c).toHaveLength(LIVENESS.prompts);
      expect(new Set(c.map((x) => x.direction))).toEqual(new Set(DIRECTIONS));
      for (const x of c) {
        expect(x.delayMs).toBeGreaterThanOrEqual(LIVENESS.minDelayMs);
        expect(x.delayMs).toBeLessThanOrEqual(LIVENESS.maxDelayMs);
      }
      orders.set(c.map((x) => x.direction).join(','), (orders.get(c.map((x) => x.direction).join(',')) ?? 0) + 1);
      firsts.set(c[0].direction, (firsts.get(c[0].direction) ?? 0) + 1);
    }
    // All 24 orders occur, none far more often than the others (uniform: 100 each).
    expect(orders.size).toBe(24);
    for (const n of orders.values()) expect(n).toBeGreaterThan(55), expect(n).toBeLessThan(150);
    for (const n of firsts.values()) expect(n).toBeGreaterThan(480), expect(n).toBeLessThan(720);
  });

  test('pauses vary, so the timing cannot be learnt', () => {
    const delays = new Set(Array.from({ length: 50 }, () => makeChallenges()[0].delayMs));
    expect(delays.size).toBeGreaterThan(20);
  });

  test('more prompts than directions never repeat a direction back to back', () => {
    const random = seeded(3);
    for (let i = 0; i < 500; i++) {
      const c = makeChallenges(random, 8);
      for (let j = 1; j < c.length; j++) expect(c[j].direction).not.toBe(c[j - 1].direction);
    }
  });

  test('the default source is the secure random generator', () => {
    for (let i = 0; i < 100; i++) {
      const r = secureRandom();
      expect(r).toBeGreaterThanOrEqual(0);
      expect(r).toBeLessThan(1);
    }
  });
});

test.describe('head pose from five landmarks', () => {
  test('a straight face reads as centre at any size, place and roll', () => {
    for (const [scale, roll] of [[40, 0], [80, 12], [160, -20]]) {
      const neutral = poseFromLandmarks(face(0, 0, 0, scale)).noseDrop;
      const pose = poseFromLandmarks(face(0, 0, roll, scale, 100, 400));
      expect(Math.abs(pose.yaw)).toBeLessThan(1e-9);
      expect(directionOf(pose, neutral)).toBe('center');
      expect(pose.eyeDistance).toBeCloseTo(scale, 5);
    }
  });

  test('turns and nods are recognised, in the person’s own left and right', () => {
    const neutral = poseFromLandmarks(face()).noseDrop;
    const read = (yaw: number, pitch: number, roll = 0) => directionOf(poseFromLandmarks(face(yaw, pitch, roll)), neutral);
    expect(read(25, 0)).toBe('left');
    expect(read(-25, 0)).toBe('right');
    expect(read(0, 22)).toBe('up');
    expect(read(0, -22)).toBe('down');
    // A tilted head turning still counts as a turn.
    expect(read(25, 0, 15)).toBe('left');
    // Small movements are neither centre nor a direction.
    expect(read(10, 0)).toBeNull();
    // A turn with a slight nod: the stronger movement wins.
    expect(read(28, 6)).toBe('left');
    expect(read(-28, 6)).toBe('right');
  });

  test('thresholds sit at roughly 20° turns and 15° nods', () => {
    const neutral = poseFromLandmarks(face()).noseDrop;
    const yawAt = (deg: number) => poseFromLandmarks(face(deg)).yaw;
    const pitchAt = (deg: number) => pitchFrom(poseFromLandmarks(face(0, deg)), neutral);
    expect(yawAt(15)).toBeLessThan(LIVENESS.turnYaw);
    expect(yawAt(22)).toBeGreaterThan(LIVENESS.turnYaw);
    expect(pitchAt(10)).toBeLessThan(LIVENESS.nodPitch);
    expect(pitchAt(18)).toBeGreaterThan(LIVENESS.nodPitch);
    expect(pitchAt(-18)).toBeLessThan(-LIVENESS.nodPitch);
  });
});

/** Drive the machine with poses at 30 fps; returns the machine after `ms`. */
function run(l: Liveness, from: number, ms: number, pose: { yaw?: number; pitch?: number; faces?: number; brightness?: number; scale?: number }) {
  let t = from;
  while (t < from + ms) {
    const o: Observation = {
      at: t, faces: pose.faces ?? 1, brightness: pose.brightness ?? 120, width: 640,
      landmarks: (pose.faces ?? 1) === 1 ? face(pose.yaw ?? 0, pose.pitch ?? 0, 0, pose.scale ?? 80) : undefined,
      frame: `frame@${t}`,
    };
    l = stepLiveness(l, o);
    t += 33;
  }
  return { l, t };
}
const POSE: Record<Direction, { yaw?: number; pitch?: number }> = { left: { yaw: 28 }, right: { yaw: -28 }, up: { pitch: 24 }, down: { pitch: -24 } };

/** The warm-up: move around (sweep left–right and up–down) and look straight ahead. */
function warmUp(l: Liveness, t: number) {
  for (const p of [{ yaw: 0 }, { yaw: 18 }, { yaw: -18 }, { pitch: 12 }, { pitch: -12 }, { yaw: 0 }]) ({ l, t } = run(l, t, 300, p));
  return { l, t };
}

test.describe('liveness check', () => {
  test('a live person following the prompts passes, with a frontal frame before each prompt', () => {
    const challenges = makeChallenges(seeded(11));
    let l = startLiveness(0, challenges), t = 0;
    ({ l, t } = warmUp(l, t));
    expect(l.state.phase).toBe('center');
    for (const c of challenges) {
      ({ l, t } = run(l, t, 400 + c.delayMs + 100, { yaw: 0 }));
      expect(l.state.phase).toBe('prompt');
      if (l.state.phase === 'prompt') expect(l.challenges[l.state.index].direction).toBe(c.direction);
      ({ l, t } = run(l, t, 600, POSE[c.direction]));
    }
    ({ l, t } = run(l, t, 500, { yaw: 0 }));
    expect(l.state.phase).toBe('passed');
    expect(l.captures).toHaveLength(challenges.length + 1);
    expect(livenessProgress(l)).toBe(1);
    // The kept frames are frontal ones.
    for (const c of l.captures) expect(Math.abs(poseFromLandmarks(c.landmarks).yaw)).toBeLessThan(LIVENESS.centerYaw);
  });

  test('a still photo never gets past the warm-up', () => {
    let l = startLiveness(0), t = 0;
    ({ l } = run(l, t, LIVENESS.warmupTimeoutMs + 500, { yaw: 2 }));
    expect(l.state).toMatchObject({ phase: 'failed', reason: 'warmup_timeout' });
  });

  test('a recorded video moving in a fixed order fails the random prompts', () => {
    // The recording turns left, right, up, down; the prompts ask a different order.
    const challenges = makeChallenges(seeded(5)).map((c) => c);
    const recorded: Direction[] = ['left', 'right', 'up', 'down'];
    if (challenges.map((c) => c.direction).join() === recorded.join()) challenges.reverse();
    let l = startLiveness(0, challenges), t = 0;
    ({ l, t } = warmUp(l, t));
    for (const d of recorded) {
      ({ l, t } = run(l, t, 1100, { yaw: 0 }));
      ({ l, t } = run(l, t, 700, POSE[d]));
      if (l.state.phase === 'failed') break;
    }
    expect(l.state.phase).not.toBe('passed');
  });

  test('the opposite direction fails, being too slow times out', () => {
    const challenges = [{ direction: 'left' as Direction, delayMs: 500 }, ...makeChallenges(seeded(1)).slice(1)];
    let l = startLiveness(0, challenges), t = 0;
    ({ l, t } = warmUp(l, t));
    ({ l, t } = run(l, t, 1000, { yaw: 0 }));
    expect(l.state.phase).toBe('prompt');
    const wrong = run(l, t, 500, { yaw: -28 }).l;
    expect(wrong.state).toMatchObject({ phase: 'failed', reason: 'wrong_direction' });
    const slow = run(l, t, LIVENESS.promptTimeoutMs + 200, { yaw: 0 }).l;
    expect(slow.state).toMatchObject({ phase: 'failed', reason: 'timeout' });
  });

  test('moving before the prompt appears starts the pause again', () => {
    let l = startLiveness(0, [{ direction: 'up', delayMs: 1200 }, ...makeChallenges(seeded(2)).slice(1)]), t = 0;
    ({ l, t } = warmUp(l, t));
    ({ l, t } = run(l, t, 400, { yaw: 0 }));
    expect(l.state.phase).toBe('waiting');
    ({ l, t } = run(l, t, 300, { pitch: 24 }));
    expect(l.state.phase).toBe('center');
  });

  test('hints for light, distance and faces; losing the face or a second face ends the check', () => {
    let l = startLiveness(0), t = 0;
    expect(run(l, t, 100, { brightness: 20 }).l.state).toMatchObject({ hint: 'too_dark' });
    expect(run(l, t, 100, { brightness: 250 }).l.state).toMatchObject({ hint: 'too_bright' });
    expect(run(l, t, 100, { scale: 30 }).l.state).toMatchObject({ hint: 'too_far' });
    expect(run(l, t, 100, { scale: 400 }).l.state).toMatchObject({ hint: 'too_close' });
    expect(run(l, t, 100, { faces: 0 }).l.state).toMatchObject({ hint: 'no_face' });
    expect(run(l, t, 300, { faces: 2 }).l.state).toMatchObject({ phase: 'warmup', hint: 'multiple_faces' });
    expect(run(l, t, LIVENESS.multipleFacesMs + 100, { faces: 2 }).l.state).toMatchObject({ phase: 'failed', reason: 'multiple_faces' });
    ({ l, t } = warmUp(l, t));
    expect(run(l, t, LIVENESS.lostFaceMs + 100, { faces: 0 }).l.state).toMatchObject({ phase: 'failed', reason: 'lost_face' });
    // A face missing only briefly is fine.
    expect(run(l, t, 500, { faces: 0 }).l.state.phase).not.toBe('failed');
  });

  test('progress grows through the warm-up and the prompts', () => {
    let l = startLiveness(0), t = 0;
    const p0 = livenessProgress(l);
    ({ l, t } = run(l, t, 600, { yaw: 18 }));
    const p1 = livenessProgress(l);
    ({ l, t } = warmUp(l, t));
    const p2 = livenessProgress(l);
    expect(p0).toBe(0);
    expect(p1).toBeGreaterThan(0);
    expect(p2).toBeCloseTo(0.2, 5);
  });
});

test.describe('alignment', () => {
  test('recovers a known scale, rotation and shift onto the template', () => {
    const angle = 0.3, scale = 2.5, shift = { x: 140, y: 90 };
    // Image points: the template rotated, scaled and moved.
    const image = TEMPLATE.map((p) => ({
      x: scale * (p.x * Math.cos(angle) - p.y * Math.sin(angle)) + shift.x,
      y: scale * (p.x * Math.sin(angle) + p.y * Math.cos(angle)) + shift.y,
    }));
    const m = similarityTransform(image);
    image.forEach((p, i) => {
      const q = apply(m, p);
      expect(q.x).toBeCloseTo(TEMPLATE[i].x, 6);
      expect(q.y).toBeCloseTo(TEMPLATE[i].y, 6);
    });
  });

  test('a synthetic face lands near the template eyes', () => {
    const pts = face(0, 0, 10, 120, 300, 200);
    const m = similarityTransform(pts);
    const le = apply(m, pts[0]), re = apply(m, pts[1]);
    expect(Math.abs(le.y - re.y)).toBeLessThan(2);
    expect(re.x - le.x).toBeGreaterThan(25);
  });

  test('identical points cannot be aligned', () => {
    const p = { x: 1, y: 1 };
    expect(() => similarityTransform([p, p, p, p, p])).toThrow('degenerate_landmarks');
  });
});
