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
import { t, type PlainMessageKey } from "#lib/i18n";
import "./VerificationFlow.css";

export type FlowStep =
  | { step: "intro" }
  | { step: "status" }
  | { step: "preparing" }
  | { step: "camera"; liveness: Liveness | null }
  | { step: "matching" }
  | { step: "done"; verifiedAt: number; expiresAt: number; demo: boolean }
  | { step: "error"; error: VerifyError };

export const PROMPT_TEXT: Record<Direction, PlainMessageKey> = {
  left: "verification.promptLeft",
  right: "verification.promptRight",
  up: "verification.promptUp",
  down: "verification.promptDown",
};
/** Arrows as seen in the mirrored preview: your left is on the left of the screen. */
const ARROW: Record<Direction, string> = { left: "←", right: "→", up: "↑", down: "↓" };

export const HINT_TEXT: Record<Exclude<Hint, null>, PlainMessageKey> = {
  no_face: "verification.hintNoFace",
  multiple_faces: "verification.hintMultipleFaces",
  too_dark: "verification.hintTooDark",
  too_bright: "verification.hintTooBright",
  too_far: "verification.hintTooFar",
  too_close: "verification.hintTooClose",
};

export const ERROR_TEXT: Record<Exclude<VerifyError, "match">, PlainMessageKey> = {
  warmup_timeout: "verification.errorWarmupTimeout",
  timeout: "verification.errorTimeout",
  wrong_direction: "verification.errorWrongDirection",
  lost_face: "verification.errorLostFace",
  multiple_faces: "verification.errorMultipleFaces",
  no_match: "verification.errorNoMatch",
  inconsistent: "verification.errorInconsistent",
  camera_denied: "verification.errorCameraDenied",
  camera_missing: "verification.errorCameraMissing",
  camera_failed: "verification.errorCameraFailed",
  models_unavailable: "verification.errorModelsUnavailable",
  no_private_photo: "verification.errorNoPrivatePhoto",
  photo_no_face: "verification.errorPhotoNoFace",
  photo_many_faces: "verification.errorPhotoManyFaces",
  picture_changed: "verification.errorPictureChanged",
  face_unclear: "verification.errorFaceUnclear",
  submit_failed: "verification.errorSubmitFailed",
};
/** The error message for a failed check ("match" has none). */
export function errorText(error: VerifyError): string {
  return error === "match" ? "" : t(ERROR_TEXT[error]);
}

function instruction(l: Liveness | null): { text: string; arrow?: string } {
  if (!l) return { text: t("verification.startingCamera") };
  const s = l.state;
  if (s.phase === "warmup") return { text: t("verification.warmup") };
  if (s.phase === "center") return { text: s.index >= l.challenges.length ? t("verification.lookStraightFinish") : t("verification.lookStraight") };
  if (s.phase === "waiting") return { text: t("verification.holdStill") };
  if (s.phase === "prompt") {
    const d = l.challenges[s.index].direction;
    return { text: t(PROMPT_TEXT[d]), arrow: ARROW[d] };
  }
  return { text: s.phase === "passed" ? t("common.done") : "" };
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
    for (const track of stream.current?.getTracks() ?? []) track.stop();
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
    notify(t("verification.removed"));
    onClose();
  }

  const l = flow.step === "camera" ? flow.liveness : null;
  const progress = l ? livenessProgress(l) : 0;
  const say = instruction(l);
  const hint = l && "hint" in l.state ? l.state.hint : null;
  const status = verification.status;

  return (
    <Modal className="verify-flow" aria-labelledby="verify-title" onClose={cancel} data-component="VerificationFlow" data-step={flow.step}>
      <button type="button" className="verify-close" aria-label={t("verification.a11yClose")} onClick={cancel}>×</button>
      {flow.step === "intro" ? (
        <form className="verify-intro" onSubmit={(e) => { e.preventDefault(); if (consent) void start(); }}>
          <h2 id="verify-title">{t("verification.introTitle")}</h2>
          <p>{t("verification.introBody")}</p>
          <ul className="verify-points">
            <li>{t("verification.pointCamera")}</li>
            <li>{demo ? t("verification.pointDemo") : t("verification.pointCompare")}</li>
            <li>{t("verification.pointNothingSaved")}</li>
            <li>{t("verification.pointExpiry")}</li>
          </ul>
          <label className="verify-consent">
            <input type="checkbox" checked={consent} onChange={(e) => setConsent(e.currentTarget.checked)} />
            <span>{demo ? t("verification.consentDemo") : t("verification.consent")}</span>
          </label>
          <p className="verify-small">{t("verification.optional")}</p>
          <div className="verify-actions">
            <button type="button" className="button outline" onClick={cancel}>{t("common.cancel")}</button>
            <button type="submit" className="button primary" disabled={!consent}>{t("verification.startCamera")}</button>
          </div>
        </form>
      ) : null}

      {flow.step === "status" ? (
        <div className="verify-result">
          <h2 id="verify-title">{t("verification.verifiedTitle")} <VerifiedBadge /></h2>
          {status?.verifiedAt && status.expiresAt ? (
            <p>{t("verification.statusBody", { date: formatDate(status.verifiedAt), until: formatDate(status.expiresAt) })}</p>
          ) : null}
          <div className="verify-actions">
            <button type="button" className="button outline" onClick={() => void remove()}>{t("verification.remove")}</button>
            <button type="button" className="button primary" onClick={() => setFlow({ step: "intro" })}>{t("verification.verifyAgain")}</button>
          </div>
        </div>
      ) : null}

      {flow.step === "preparing" ? (
        <div className="verify-busy" role="status">
          <h2 id="verify-title">{t("verification.preparingTitle")}</h2>
          <p>{t("verification.preparingBody")}</p>
          <span className="verify-spinner" aria-hidden="true" />
          <div className="verify-actions"><button type="button" className="button outline" onClick={cancel}>{t("common.cancel")}</button></div>
        </div>
      ) : null}

      {flow.step === "camera" ? (
        <div className="verify-camera">
          <h2 id="verify-title" className="sr-only">{t("verification.faceCheck")}</h2>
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
          <p className="verify-hint" aria-live="polite">{hint ? t(HINT_TEXT[hint]) : " "}</p>
          <div className="verify-meter" role="progressbar" aria-label={t("verification.a11yProgress")} aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(progress * 100)}>
            <span style={{ width: `${progress * 100}%` }} />
          </div>
          <div className="verify-actions"><button type="button" className="button outline" onClick={cancel}>{t("common.cancel")}</button></div>
        </div>
      ) : null}

      {flow.step === "matching" ? (
        <div className="verify-busy" role="status">
          <h2 id="verify-title">{t("verification.matchingTitle")}</h2>
          <p>{t("verification.matchingBody")}</p>
          <span className="verify-spinner" aria-hidden="true" />
        </div>
      ) : null}

      {flow.step === "done" ? (
        <div className="verify-result">
          <h2 id="verify-title">{t("verification.verifiedTitle")} <VerifiedBadge /></h2>
          <p>{t("verification.doneBody", { until: formatDate(flow.expiresAt) })}</p>
          {flow.demo ? <p className="verify-small">{t("verification.doneDemo")}</p> : null}
          <div className="verify-actions"><button type="button" className="button primary" onClick={onClose}>{t("common.done")}</button></div>
        </div>
      ) : null}

      {flow.step === "error" ? (
        <div className="verify-result" role="alert">
          <h2 id="verify-title">{flow.error === "no_match" ? t("verification.noMatchTitle") : t("verification.notVerifiedTitle")}</h2>
          <p>{errorText(flow.error)}</p>
          <div className="verify-actions">
            <button type="button" className="button outline" onClick={cancel}>{t("common.close")}</button>
            {flow.error !== "no_private_photo" && flow.error !== "camera_missing" ? (
              <button type="button" className="button primary" onClick={() => setFlow({ step: "intro" })}>{t("common.retry")}</button>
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
