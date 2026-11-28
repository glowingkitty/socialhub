/**
 * Optional profile verification (docs/specs/profile-verification.md): consent, a live camera
 * check with random head-movement prompts, the face match with the private photo, and the result.
 * Everything runs on this device; only the signed result is sent. Opened from the "Verify your
 * profile" card on the own profile and from the settings menu. Apple: `VerificationFlowView`.
 */
import { useEffect, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import { useStore } from "#lib/store";
import { livenessProgress, type Direction, type Hint, type Liveness } from "#lib/verification/challenge";
import {
  errorCode, loadTracker, matchFaces, openCamera, preparePhoto, runLiveness, submitResult, type VerifyError,
} from "#lib/verification/session";
import { closeVerification, formatDate, refreshVerification, setVerified, verification } from "#lib/verification/state";
import { notify } from "#lib/demo";
import VerifiedBadge from "./VerifiedBadge";
import "./VerificationFlow.css";

export type FlowStep =
  | { step: "intro" }
  | { step: "status" }
  | { step: "preparing" }
  | { step: "camera"; liveness: Liveness | null }
  | { step: "matching" }
  | { step: "done"; verifiedAt: number; expiresAt: number; demo: boolean }
  | { step: "error"; error: VerifyError };

export const PROMPT_TEXT: Record<Direction, string> = {
  left: "Turn your head to your left",
  right: "Turn your head to your right",
  up: "Look up",
  down: "Look down",
};
/** Arrows as seen in the mirrored preview: your left is on the left of the screen. */
const ARROW: Record<Direction, string> = { left: "←", right: "→", up: "↑", down: "↓" };

export const HINT_TEXT: Record<Exclude<Hint, null>, string> = {
  no_face: "We can’t see your face. Move into the oval.",
  multiple_faces: "Only you should be in view.",
  too_dark: "It’s too dark. Face a window or a lamp.",
  too_bright: "Too much light. Avoid bright light behind or on you.",
  too_far: "Come a little closer.",
  too_close: "Move back a little.",
};

export const ERROR_TEXT: Record<VerifyError, string> = {
  warmup_timeout: "We couldn’t see enough movement. Move your head slowly around at the start.",
  timeout: "That took too long. Follow each prompt within a few seconds.",
  wrong_direction: "That was the other direction. Try again and follow the arrow.",
  lost_face: "We lost sight of your face. Stay inside the oval.",
  multiple_faces: "Another face was in view. Make sure only you are in the picture.",
  no_match: "Your face didn’t match your private photo. Use a recent, clear photo of yourself, then try again.",
  inconsistent: "The check saw more than one person. Try again on your own.",
  match: "",
  camera_denied: "Camera access is blocked. Allow the camera for SocialHub in your browser settings, then try again.",
  camera_missing: "No camera found on this device.",
  camera_failed: "The camera couldn’t start. Close other apps using it and try again.",
  models_unavailable: "The face check couldn’t load. Check your connection and try again.",
  no_private_photo: "Add a private photo of yourself first: verification compares your face with it.",
  photo_no_face: "We couldn’t find one clear face in your private photo. Choose a clearer photo first.",
  photo_many_faces: "Your private photo shows more than one face. Choose a photo of only you first.",
  picture_changed: "Your private photo changed during the check. Try again.",
  face_unclear: "We couldn’t see enough detail of your face. Find better light and try again.",
  submit_failed: "The result couldn’t be saved. Check your connection and try again.",
};

function instruction(l: Liveness | null): { text: string; arrow?: string } {
  if (!l) return { text: "Starting the camera…" };
  const s = l.state;
  if (s.phase === "warmup") return { text: "Move your head slowly around, like drawing a circle with your nose" };
  if (s.phase === "center") return { text: s.index >= l.challenges.length ? "Look straight at the camera to finish" : "Look straight at the camera" };
  if (s.phase === "waiting") return { text: "Hold still…" };
  if (s.phase === "prompt") {
    const d = l.challenges[s.index].direction;
    return { text: PROMPT_TEXT[d], arrow: ARROW[d] };
  }
  return { text: s.phase === "passed" ? "Done" : "" };
}

export interface VerificationFlowProps {
  onClose: () => void;
  /** Start somewhere else than the consent (previews and tests). */
  initial?: FlowStep;
}

export default function VerificationFlow({ onClose, initial }: VerificationFlowProps) {
  useStore();
  const b = backend().verification;
  const demo = b?.mode === "demo";
  const verified = verification.status?.state === "verified";
  const [flow, setFlow] = useState<FlowStep>(initial ?? (verified ? { step: "status" } : { step: "intro" }));
  const [consent, setConsent] = useState(false);
  const video = useRef<HTMLVideoElement>(null);
  const abort = useRef<AbortController | null>(null);
  const stream = useRef<MediaStream | null>(null);

  function stopCamera() {
    abort.current?.abort();
    abort.current = null;
    for (const t of stream.current?.getTracks() ?? []) t.stop();
    stream.current = null;
  }
  useEffect(() => stopCamera, []);

  async function start() {
    if (!b) return;
    const blocker = b.blocker();
    if (blocker === "no_private_photo") return setFlow({ step: "error", error: "no_private_photo" });
    setFlow({ step: "preparing" });
    const controller = new AbortController();
    abort.current = controller;
    let tracker: Awaited<ReturnType<typeof loadTracker>> | null = null;
    try {
      tracker = await loadTracker();
      const photo = await preparePhoto(tracker);
      stream.current = await openCamera();
      if (controller.signal.aborted) return;
      setFlow({ step: "camera", liveness: null });
      // The video element mounts with the camera step: wait for it (a busy page can take more
      // than one frame to commit the step), up to about two seconds.
      let v = video.current;
      for (let frame = 0; !v && frame < 120 && !controller.signal.aborted; frame++) {
        await new Promise((r) => requestAnimationFrame(r));
        v = video.current;
      }
      if (controller.signal.aborted) return;
      if (!v) throw new Error("camera_failed");
      v.srcObject = stream.current;
      await v.play();
      const { liveness, faces } = await runLiveness(v, tracker, (l) => setFlow({ step: "camera", liveness: l }), controller.signal);
      stopCamera();
      if (liveness.state.phase === "failed") {
        photo?.pixels.fill(0);
        return setFlow({ step: "error", error: liveness.state.reason });
      }
      setFlow({ step: "matching" });
      if (photo) {
        const outcome = await matchFaces(photo.pixels, faces);
        if (outcome !== "match") return setFlow({ step: "error", error: outcome });
      } else {
        for (const f of faces) f.fill(0);
      }
      const status = await submitResult(photo?.sha256 ?? null, liveness.challenges.length);
      setVerified(status);
      setFlow({ step: "done", verifiedAt: status.verifiedAt ?? Date.now(), expiresAt: status.expiresAt ?? Date.now(), demo: !photo });
    } catch (error) {
      if (error instanceof DOMException && error.name === "AbortError") return;
      stopCamera();
      setFlow({ step: "error", error: errorCode(error) });
    } finally {
      tracker?.close();
    }
  }

  function cancel() {
    stopCamera();
    onClose();
  }

  async function remove() {
    if (!b) return;
    await b.remove();
    setVerified({ state: "none" });
    notify("Verification removed.");
    onClose();
  }

  const l = flow.step === "camera" ? flow.liveness : null;
  const progress = l ? livenessProgress(l) : 0;
  const say = instruction(l);
  const hint = l && "hint" in l.state ? l.state.hint : null;
  const status = verification.status;

  return (
    <Modal className="verify-flow" aria-labelledby="verify-title" onClose={cancel} data-component="VerificationFlow" data-step={flow.step}>
      <button type="button" className="verify-close" aria-label="Close verification" onClick={cancel}>×</button>
      {flow.step === "intro" ? (
        <form className="verify-intro" onSubmit={(e) => { e.preventDefault(); if (consent) void start(); }}>
          <h2 id="verify-title">Verify your profile</h2>
          <p>Show people you’ve met that your private photo is really you, and recent.</p>
          <ul className="verify-points">
            <li>Your camera opens and asks you to move your head a few times, in a random order.</li>
            <li>{demo ? "In this demo, only the movement check runs." : "Your face is compared with your private photo, on this device."}</li>
            <li>No video, photos or face data are saved or sent. SocialHub only stores that you verified, when, and which photo it was.</li>
            <li>The badge ends when you change your private photo, or after 12 months. You can remove it any time.</li>
          </ul>
          <label className="verify-consent">
            <input type="checkbox" checked={consent} onChange={(e) => setConsent(e.currentTarget.checked)} />
            <span>I agree that SocialHub uses my camera image to check that I’m live{demo ? "" : " and match my private photo"}, on this device only.</span>
          </label>
          <p className="verify-small">Verification is optional. If moving your head is hard for you, you can skip it; nothing else depends on it.</p>
          <div className="verify-actions">
            <button type="button" className="button outline" onClick={cancel}>Cancel</button>
            <button type="submit" className="button primary" disabled={!consent}>Start camera</button>
          </div>
        </form>
      ) : null}

      {flow.step === "status" ? (
        <div className="verify-result">
          <h2 id="verify-title">Your profile is verified <VerifiedBadge /></h2>
          {status?.verifiedAt && status.expiresAt ? (
            <p>Verified on {formatDate(status.verifiedAt)}. People you’ve met see the badge until {formatDate(status.expiresAt)} or until you change your private photo.</p>
          ) : null}
          <div className="verify-actions">
            <button type="button" className="button outline" onClick={() => void remove()}>Remove verification</button>
            <button type="button" className="button primary" onClick={() => setFlow({ step: "intro" })}>Verify again</button>
          </div>
        </div>
      ) : null}

      {flow.step === "preparing" ? (
        <div className="verify-busy" role="status">
          <h2 id="verify-title">Getting ready…</h2>
          <p>Loading the face check on this device.</p>
          <span className="verify-spinner" aria-hidden="true" />
          <div className="verify-actions"><button type="button" className="button outline" onClick={cancel}>Cancel</button></div>
        </div>
      ) : null}

      {flow.step === "camera" ? (
        <div className="verify-camera">
          <h2 id="verify-title" className="sr-only">Face check</h2>
          <div className="verify-stage">
            <video ref={video} className="verify-video" playsInline muted aria-hidden="true" />
            <svg className="verify-overlay" viewBox="0 0 300 400" aria-hidden="true" preserveAspectRatio="xMidYMid slice">
              <defs>
                <mask id="verify-oval">
                  <rect width="300" height="400" fill="white" />
                  <ellipse cx="150" cy="190" rx="105" ry="140" fill="black" />
                </mask>
              </defs>
              <rect width="300" height="400" className="verify-dim" mask="url(#verify-oval)" />
              <ellipse cx="150" cy="190" rx="112" ry="147" className="verify-track" />
              <ellipse cx="150" cy="190" rx="112" ry="147" className="verify-ring" pathLength={100}
                style={{ strokeDasharray: `${progress * 100} 100` }} />
            </svg>
            {say.arrow ? <span className="verify-arrow" data-direction={l && l.state.phase === "prompt" ? l.challenges[l.state.index].direction : undefined} aria-hidden="true">{say.arrow}</span> : null}
          </div>
          <p className="verify-say" aria-live="assertive">{say.text}</p>
          <p className="verify-hint" aria-live="polite">{hint ? HINT_TEXT[hint] : " "}</p>
          <div className="verify-meter" role="progressbar" aria-label="Face check progress" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(progress * 100)}>
            <span style={{ width: `${progress * 100}%` }} />
          </div>
          <div className="verify-actions"><button type="button" className="button outline" onClick={cancel}>Cancel</button></div>
        </div>
      ) : null}

      {flow.step === "matching" ? (
        <div className="verify-busy" role="status">
          <h2 id="verify-title">Comparing with your private photo…</h2>
          <p>This happens on this device and takes a few seconds.</p>
          <span className="verify-spinner" aria-hidden="true" />
        </div>
      ) : null}

      {flow.step === "done" ? (
        <div className="verify-result">
          <h2 id="verify-title">Your profile is verified <VerifiedBadge /></h2>
          <p>People you’ve met now see the badge next to your name, until {formatDate(flow.expiresAt)} or until you change your private photo.</p>
          {flow.demo ? <p className="verify-small">Demo: saved in this browser only. With an account, your face is also compared with your private photo.</p> : null}
          <div className="verify-actions"><button type="button" className="button primary" onClick={onClose}>Done</button></div>
        </div>
      ) : null}

      {flow.step === "error" ? (
        <div className="verify-result" role="alert">
          <h2 id="verify-title">{flow.error === "no_match" ? "No match" : "Not verified yet"}</h2>
          <p>{ERROR_TEXT[flow.error]}</p>
          <div className="verify-actions">
            <button type="button" className="button outline" onClick={cancel}>Close</button>
            {flow.error !== "no_private_photo" && flow.error !== "camera_missing" ? (
              <button type="button" className="button primary" onClick={() => setFlow({ step: "intro" })}>Try again</button>
            ) : null}
          </div>
        </div>
      ) : null}
    </Modal>
  );
}

/** Mounted once in the app shell: opens when `verification.open` is set (card or settings menu). */
export function VerificationFlowHost() {
  useStore();
  // The own status for the settings menu and the badge, once per app start.
  useEffect(() => {
    void refreshVerification();
  }, []);
  if (!verification.open) return null;
  return <VerificationFlow onClose={closeVerification} />;
}
