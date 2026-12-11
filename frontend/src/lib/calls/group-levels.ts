/**
 * Group call video quality (docs/specs/calls.md "Group calls", "Adaptive quality"). No imports, so
 * unit specs and both apps' references share it. Apple: `GroupVideoLevels` in `GroupCalls.swift`
 * (same numbers).
 */
/**
 * Encoder limits for group video (each device encodes once per video peer, so lower than
 * one-to-one): 360p, then 240p, 180p and 120p. Apple: `GroupVideoLevels` (same numbers).
 */
export const GROUP_VIDEO_LEVELS = [
  { maxBitrate: 450_000, scaleResolutionDownBy: 1, maxFramerate: 24 },
  { maxBitrate: 250_000, scaleResolutionDownBy: 1.5, maxFramerate: 20 },
  { maxBitrate: 140_000, scaleResolutionDownBy: 2, maxFramerate: 15 },
  { maxBitrate: 70_000, scaleResolutionDownBy: 3, maxFramerate: 10 },
] as const;
/** The camera's capture for group calls: 640×360 at 24 fps (the encoders scale down from it). */
export const GROUP_CAPTURE = { width: 640, height: 360, frameRate: 24 } as const;

/**
 * The video level (0 = 360p … 3 = 120p) for one connection from what the device knows:
 * the connection's available outgoing bitrate (shared by the device's video streams), whether
 * the encoder reported it is CPU-limited, the device's pressure (`nominal`, `fair`, `serious`,
 * `critical`; Compute Pressure on the web, thermal state on Apple) and a low battery that isn't
 * charging. The worst of them wins.
 */
export function groupVideoLevel(input: { available?: number; streams?: number; cpuLimited?: boolean; pressure?: string; batteryLow?: boolean }): number {
  const share = input.available ? input.available / Math.max(1, input.streams ?? 1) : undefined;
  let level = 0;
  if (share !== undefined) level = share >= 420_000 ? 0 : share >= 230_000 ? 1 : share >= 120_000 ? 2 : 3;
  if (input.cpuLimited) level = Math.max(level, 1);
  if (input.pressure === "serious") level = Math.max(level, 2);
  if (input.pressure === "critical") level = Math.max(level, 3);
  if (input.batteryLow) level = Math.max(level, 1);
  return Math.min(3, level);
}
