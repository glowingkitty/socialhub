/**
 * The liveness check of profile verification (docs/specs/profile-verification.md): a pure state
 * machine fed with one observation per camera frame. The Apple app has the same machine in
 * `SocialHubKit/Verification.swift` with the same constants and tests.
 *
 * 1. Warm-up: the person moves their head around until the camera has seen a clear range of
 *    poses (a printed photo or a still image on a screen can't do that), and a few frames
 *    looking straight ahead give the person's neutral pose.
 * 2. Prompts: the four directions in a random order (from `crypto.getRandomValues`), each after
 *    a random pause, so a recorded video can't follow them. Before each prompt the person looks
 *    straight ahead; that frontal frame is kept for the face match. A prompt passes when the head
 *    holds the asked pose briefly; the opposite pose or running out of time fails the check.
 * 3. Passed: the kept frontal frames go to the face match, on this device only.
 */
import { pitchFrom, poseFromLandmarks, type FivePoints, type Pose } from "./pose";

export type Direction = "left" | "right" | "up" | "down";
export const DIRECTIONS: readonly Direction[] = ["left", "right", "up", "down"];

export const LIVENESS = {
  /** Prompts per check (the server accepts 3–8). */
  prompts: 4,
  /** A turn counts beyond this yaw (≈ 20°), a nod beyond this pitch (≈ 15°). */
  turnYaw: 0.18,
  nodPitch: 0.22,
  /** "Looking straight ahead" below these. */
  centerYaw: 0.08,
  centerPitch: 0.1,
  /** How long a pose must be held. */
  holdMs: 250,
  centerHoldMs: 300,
  /** Random pause before each prompt appears. */
  minDelayMs: 400,
  maxDelayMs: 1200,
  /** Time to follow a prompt. */
  promptTimeoutMs: 5000,
  /** Warm-up: the head must cover this yaw and nose-drop range within the time. */
  warmupYawSpan: 0.24,
  warmupDropSpan: 0.06,
  warmupMinFrames: 12,
  warmupCenterFrames: 3,
  warmupTimeoutMs: 20000,
  /** No face this long during the prompts ends the check; a second face this long too. */
  lostFaceMs: 1500,
  multipleFacesMs: 600,
  /** Mean brightness (0–255) of the face area. */
  darkBelow: 45,
  brightAbove: 235,
  /** Eye distance as a share of the frame width. */
  minEyeShare: 0.08,
  maxEyeShare: 0.45,
} as const;

export interface Challenge {
  direction: Direction;
  /** Pause before the prompt appears, after the person looks straight ahead. */
  delayMs: number;
}

/** Uniform random number in [0, 1) from the platform's secure random source. */
export function secureRandom(): number {
  const word = new Uint32Array(1);
  crypto.getRandomValues(word);
  return word[0] / 2 ** 32;
}

/** The prompts: every direction once in a random order (Fisher–Yates), each with a random pause. */
export function makeChallenges(random: () => number = secureRandom, count: number = LIVENESS.prompts): Challenge[] {
  const order = [...DIRECTIONS];
  for (let i = order.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [order[i], order[j]] = [order[j], order[i]];
  }
  const out: Challenge[] = [];
  for (let i = 0; i < count; i++) {
    // More prompts than directions: continue with a new shuffle that doesn't repeat the last one.
    let direction = order[i % order.length];
    if (i >= order.length && direction === out[i - 1].direction) direction = order[(i + 1) % order.length];
    const delayMs = Math.round(LIVENESS.minDelayMs + random() * (LIVENESS.maxDelayMs - LIVENESS.minDelayMs));
    out.push({ direction, delayMs });
  }
  return out;
}

/** One camera frame as the tracker saw it. `frame` is whatever the app keeps for the match. */
export interface Observation<F = unknown> {
  at: number;
  faces: number;
  landmarks?: FivePoints;
  /** Mean brightness 0–255 of the face area (or the whole frame without a face). */
  brightness: number;
  width: number;
  frame?: F;
}

/** Shown while the check runs; it doesn't end it. */
export type Hint = "no_face" | "multiple_faces" | "too_dark" | "too_bright" | "too_far" | "too_close" | null;
/** Why a check ended without passing. */
export type Failure = "warmup_timeout" | "timeout" | "wrong_direction" | "lost_face" | "multiple_faces";

export interface Capture<F = unknown> { frame?: F; landmarks: FivePoints; at: number }

export type LivenessState<F = unknown> =
  | { phase: "warmup"; startedAt: number; hint: Hint; frames: number; yawMin: number; yawMax: number; dropMin: number; dropMax: number; neutral: number[]; progress: number }
  | { phase: "center"; index: number; since: number | null; hint: Hint }
  | { phase: "waiting"; index: number; showAt: number; hint: Hint }
  | { phase: "prompt"; index: number; shownAt: number; holdSince: number | null; wrongSince: number | null; hint: Hint }
  | { phase: "passed"; at: number }
  | { phase: "failed"; reason: Failure; at: number };

export interface Liveness<F = unknown> {
  challenges: Challenge[];
  /** The person's neutral nose position (set after the warm-up). */
  neutral: number;
  state: LivenessState<F>;
  /** Frontal frames kept for the face match, one before each prompt and one at the end. */
  captures: Capture<F>[];
  /** Since when no face / several faces were seen (for the failures). */
  noFaceSince: number | null;
  manyFacesSince: number | null;
}

export function startLiveness<F = unknown>(now: number, challenges: Challenge[] = makeChallenges()): Liveness<F> {
  return {
    challenges,
    neutral: 0.5,
    state: { phase: "warmup", startedAt: now, hint: null, frames: 0, yawMin: Infinity, yawMax: -Infinity, dropMin: Infinity, dropMax: -Infinity, neutral: [], progress: 0 },
    captures: [],
    noFaceSince: null,
    manyFacesSince: null,
  };
}

/** Which way the head points now, if clearly one way. */
export function directionOf(pose: Pose, neutral: number): Direction | "center" | null {
  const pitch = pitchFrom(pose, neutral);
  if (Math.abs(pose.yaw) < LIVENESS.centerYaw && Math.abs(pitch) < LIVENESS.centerPitch) return "center";
  // The stronger of the two movements decides (a turn often comes with a slight nod).
  const yawShare = Math.abs(pose.yaw) / LIVENESS.turnYaw;
  const pitchShare = Math.abs(pitch) / LIVENESS.nodPitch;
  if (yawShare >= 1 && yawShare >= pitchShare) return pose.yaw > 0 ? "left" : "right";
  if (pitchShare >= 1) return pitch > 0 ? "up" : "down";
  return null;
}

const OPPOSITE: Record<Direction, Direction> = { left: "right", right: "left", up: "down", down: "up" };

function hintFor(o: Observation, pose: Pose | null): Hint {
  if (o.faces > 1) return "multiple_faces";
  if (o.brightness < LIVENESS.darkBelow) return "too_dark";
  if (o.brightness > LIVENESS.brightAbove) return "too_bright";
  if (!pose || o.faces === 0) return "no_face";
  const share = pose.eyeDistance / Math.max(1, o.width);
  if (share < LIVENESS.minEyeShare) return "too_far";
  if (share > LIVENESS.maxEyeShare) return "too_close";
  return null;
}

const median = (values: number[]) => {
  const v = [...values].sort((a, b) => a - b);
  return v.length ? v[Math.floor(v.length / 2)] : 0.5;
};

/** Feed one observation; returns the next state (the input is not changed). */
export function stepLiveness<F>(l: Liveness<F>, o: Observation<F>): Liveness<F> {
  const s = l.state;
  if (s.phase === "passed" || s.phase === "failed") return l;
  const next: Liveness<F> = { ...l, captures: l.captures };
  const usable = o.faces === 1 && o.landmarks;
  const pose = usable ? poseFromLandmarks(o.landmarks!) : null;
  const hint = hintFor(o, pose);
  next.noFaceSince = o.faces === 0 ? l.noFaceSince ?? o.at : null;
  next.manyFacesSince = o.faces > 1 ? l.manyFacesSince ?? o.at : null;
  const fail = (reason: Failure): Liveness<F> => ({ ...next, state: { phase: "failed", reason, at: o.at } });

  if (next.manyFacesSince !== null && o.at - next.manyFacesSince >= LIVENESS.multipleFacesMs) return fail("multiple_faces");

  if (s.phase === "warmup") {
    if (o.at - s.startedAt > LIVENESS.warmupTimeoutMs) return fail("warmup_timeout");
    const w = { ...s, hint };
    if (pose && hint === null) {
      w.frames += 1;
      w.yawMin = Math.min(w.yawMin, pose.yaw);
      w.yawMax = Math.max(w.yawMax, pose.yaw);
      w.dropMin = Math.min(w.dropMin, pose.noseDrop);
      w.dropMax = Math.max(w.dropMax, pose.noseDrop);
      if (Math.abs(pose.yaw) < LIVENESS.centerYaw) w.neutral = [...w.neutral, pose.noseDrop];
    }
    const yawPart = Math.min(1, Math.max(0, w.yawMax - w.yawMin) / LIVENESS.warmupYawSpan);
    const dropPart = Math.min(1, Math.max(0, w.dropMax - w.dropMin) / LIVENESS.warmupDropSpan);
    const framePart = Math.min(1, w.frames / LIVENESS.warmupMinFrames);
    const centerPart = Math.min(1, w.neutral.length / LIVENESS.warmupCenterFrames);
    w.progress = (yawPart + dropPart + framePart + centerPart) / 4;
    if (w.progress >= 1) {
      return { ...next, neutral: median(w.neutral), state: { phase: "center", index: 0, since: null, hint } };
    }
    return { ...next, state: w };
  }

  // Prompts: a face missing for too long ends the check.
  if (next.noFaceSince !== null && o.at - next.noFaceSince >= LIVENESS.lostFaceMs) return fail("lost_face");
  const dir = pose ? directionOf(pose, l.neutral) : null;

  if (s.phase === "center") {
    if (dir !== "center" || hint !== null) return { ...next, state: { ...s, since: null, hint } };
    const since = s.since ?? o.at;
    if (o.at - since < LIVENESS.centerHoldMs) return { ...next, state: { ...s, since, hint } };
    // Looking straight ahead: keep this frame for the face match, then (maybe) the next prompt.
    next.captures = [...l.captures, { frame: o.frame, landmarks: o.landmarks!, at: o.at }];
    if (s.index >= l.challenges.length) return { ...next, state: { phase: "passed", at: o.at } };
    return { ...next, state: { phase: "waiting", index: s.index, showAt: o.at + l.challenges[s.index].delayMs, hint } };
  }

  if (s.phase === "waiting") {
    // Moving before the prompt is known: look straight ahead again first.
    if (dir !== "center" && dir !== null) return { ...next, state: { phase: "center", index: s.index, since: null, hint } };
    if (o.at < s.showAt) return { ...next, state: { ...s, hint } };
    return { ...next, state: { phase: "prompt", index: s.index, shownAt: o.at, holdSince: null, wrongSince: null, hint } };
  }

  // phase === "prompt"
  const want = l.challenges[s.index].direction;
  if (o.at - s.shownAt > LIVENESS.promptTimeoutMs) return fail("timeout");
  const holdSince = dir === want ? s.holdSince ?? o.at : null;
  const wrongSince = dir === OPPOSITE[want] ? s.wrongSince ?? o.at : null;
  if (wrongSince !== null && o.at - wrongSince >= LIVENESS.holdMs) return fail("wrong_direction");
  if (holdSince !== null && o.at - holdSince >= LIVENESS.holdMs) {
    return { ...next, state: { phase: "center", index: s.index + 1, since: null, hint } };
  }
  return { ...next, state: { ...s, holdSince, wrongSince, hint } };
}

/** 0–1 for the progress ring: the warm-up is the first fifth, then each prompt. */
export function livenessProgress(l: Liveness): number {
  const s = l.state;
  const n = l.challenges.length;
  if (s.phase === "passed") return 1;
  if (s.phase === "failed") return 0;
  if (s.phase === "warmup") return 0.2 * s.progress;
  return 0.2 + (0.8 * s.index) / n;
}
