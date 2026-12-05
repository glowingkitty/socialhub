/**
 * Head pose from five face landmarks (both eyes, nose tip, both mouth corners), in the raw,
 * unmirrored camera image (x to the right, y down). The same formula runs in the Apple app
 * (`SocialHubKit/Verification.swift`), so both apps judge the head movement prompts alike:
 * the web gets the points from YuNet (in the face worker), Apple from Vision.
 *
 * Conventions, from the person's own point of view: `yaw > 0` = turned to their left,
 * `pitch > 0` = looking up. Values are unitless ratios: with the nose tip ≈ 0.55 eye distances
 * in front of the eyes, a 20° turn gives `yaw` ≈ 0.2 and a 20° nod `pitch` ≈ ±0.33
 * (tests project a synthetic 3D face to check this).
 */
export interface Point { x: number; y: number }
/** Order as in the ArcFace alignment template: left eye, right eye (in the image), nose, mouth left, mouth right. */
export type FivePoints = [Point, Point, Point, Point, Point];

export interface Pose {
  /** Nose offset from the eye midpoint, in eye distances: > 0 when the person turned to their left. */
  yaw: number;
  /** Where the nose sits between the eye line (0) and the mouth line (1); compared with a neutral baseline. */
  noseDrop: number;
  /** Roll in radians (eye line tilt). */
  roll: number;
  /** Eye distance in pixels (face size). */
  eyeDistance: number;
}

const mid = (a: Point, b: Point): Point => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 });

export function poseFromLandmarks(p: FivePoints): Pose {
  const [le, re, nose, ml, mr] = p;
  const eyes = mid(le, re);
  const mouth = mid(ml, mr);
  const dx = re.x - le.x, dy = re.y - le.y;
  const eyeDistance = Math.hypot(dx, dy) || 1;
  const roll = Math.atan2(dy, dx);
  // Undo the roll so a tilted head doesn't read as a turn.
  const c = Math.cos(-roll), s = Math.sin(-roll);
  const rot = (q: Point) => ({ x: (q.x - eyes.x) * c - (q.y - eyes.y) * s, y: (q.x - eyes.x) * s + (q.y - eyes.y) * c });
  const n = rot(nose), m = rot(mouth);
  // Raw front camera: the person's left is the image's right, so a turn to their left moves the nose right.
  const yaw = n.x / eyeDistance;
  const noseDrop = m.y !== 0 ? n.y / m.y : 0.5;
  return { yaw, noseDrop, roll, eyeDistance };
}

/** Pitch relative to the person's own neutral pose: > 0 looking up (the nose moves towards the eyes). */
export function pitchFrom(pose: Pose, neutralNoseDrop: number): number {
  return (neutralNoseDrop - pose.noseDrop) * 2;
}
