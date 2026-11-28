import type { VerificationFlowProps } from "./VerificationFlow";

const props: VerificationFlowProps = { onClose: () => {} };
export default props;
export const variants: Record<string, VerificationFlowProps> = {
  matching: { ...props, initial: { step: "matching" } },
  done: { ...props, initial: { step: "done", verifiedAt: Date.UTC(2026, 10, 28), expiresAt: Date.UTC(2027, 10, 28), demo: false } },
  no_match: { ...props, initial: { step: "error", error: "no_match" } },
  camera_denied: { ...props, initial: { step: "error", error: "camera_denied" } },
  no_private_photo: { ...props, initial: { step: "error", error: "no_private_photo" } },
};

import { startLiveness, type Liveness } from "#lib/verification/challenge";
const challenges = [
  { direction: "up" as const, delayMs: 600 },
  { direction: "left" as const, delayMs: 900 },
  { direction: "down" as const, delayMs: 500 },
  { direction: "right" as const, delayMs: 700 },
];
const at = (state: Liveness["state"]): Liveness => ({ ...startLiveness(0, challenges), state });
variants.warmup = { ...props, initial: { step: "camera", liveness: at({ phase: "warmup", startedAt: 0, hint: null, frames: 4, yawMin: -0.1, yawMax: 0.05, dropMin: 0.5, dropMax: 0.52, neutral: [], progress: 0.4 }) } };
variants.prompt = { ...props, initial: { step: "camera", liveness: at({ phase: "prompt", index: 1, shownAt: 0, holdSince: null, wrongSince: null, hint: null }) } };
variants.tooDark = { ...props, initial: { step: "camera", liveness: at({ phase: "center", index: 2, since: null, hint: "too_dark" }) } };
