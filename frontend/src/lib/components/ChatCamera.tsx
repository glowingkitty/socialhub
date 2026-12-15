import { useCallback, useEffect, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { mediaClock } from "#lib/chat-media";
import { t, useLanguage, type MessageKey } from "#lib/i18n";
import "./ChatCamera.css";

/**
 * The in-app camera for the chat composer (Signal's camera button): tap the shutter for a photo,
 * hold it (or switch to Video and tap) to record, flip between cameras, flash where the device
 * has a torch. The result is handed back as Files; they go through the normal media preview and
 * the end-to-end encrypted send path. Nothing here stores or uploads anything: the stream and
 * the recording stay in this page's memory, and every track stops when the camera closes.
 * Apple counterpart: ChatCamera.swift.
 */

/** Longest recording (the same 3-minute limit as post videos). */
export const MAX_CAMERA_VIDEO_SECONDS = 180;
const HOLD_MS = 350;

export type CameraAvailability = "camera" | "input" | "none";

/**
 * Whether the camera button shows: a live camera (getUserMedia on a secure page with a video
 * input), else on a phone the system camera through `<input capture>`, else nothing.
 */
export async function cameraAvailability(): Promise<CameraAvailability> {
  const media = typeof navigator === "undefined" ? undefined : navigator.mediaDevices;
  if (window.isSecureContext && media?.getUserMedia) {
    const list = await media.enumerateDevices?.().catch(() => undefined);
    // No list (blocked) cannot say "no camera": keep the button, the open reports the problem.
    if (!list || list.some((device) => device.kind === "videoinput")) return "camera";
    return "none";
  }
  return window.matchMedia("(pointer: coarse)").matches ? "input" : "none";
}

type Problem = "denied" | "missing" | "busy" | "failed";
const problemText = {
  denied: "chats.camDenied",
  missing: "chats.camMissing",
  busy: "chats.camBusy",
  failed: "chats.camFailed",
} as const satisfies Record<Problem, MessageKey>;
function problemOf(error: unknown): Problem {
  const name = (error as { name?: string })?.name;
  if (name === "NotAllowedError" || name === "SecurityError") return "denied";
  if (name === "NotFoundError" || name === "OverconstrainedError") return "missing";
  if (name === "NotReadableError" || name === "AbortError") return "busy";
  return "failed";
}

function videoType() {
  if (typeof MediaRecorder === "undefined") return undefined;
  return ["video/mp4;codecs=avc1,mp4a.40.2", "video/mp4", "video/webm;codecs=vp9,opus", "video/webm;codecs=vp8,opus", "video/webm"]
    .find((type) => MediaRecorder.isTypeSupported(type));
}
const stopAll = (stream?: MediaStream | null) => stream?.getTracks().forEach((track) => track.stop());
const stamp = () => new Date().toISOString().slice(0, 19).replace(/[-:]/g, "").replace("T", "-");

interface Props {
  onClose: () => void;
  /** One captured photo or video. The camera closes itself afterwards. */
  onCapture: (file: File) => void;
  /**
   * "Record a video message" after an unanswered video call (lib/calls/leave-message.ts): Video
   * mode on the front camera, with recording limited to `maxSeconds`. The call's
   * open camera and microphone (`stream`) are used when they are still live.
   */
  message?: { stream: MediaStream | null; maxSeconds: number };
}

export default function ChatCamera({ onClose, onCapture, message }: Props) {
  const video = useRef<HTMLVideoElement>(null);
  const stream = useRef<MediaStream | null>(null);
  const audio = useRef<MediaStream | null>(null);
  const recorder = useRef<MediaRecorder | null>(null);
  const chunks = useRef<Blob[]>([]);
  const holdTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const held = useRef(false);
  useLanguage();
  const [facing, setFacing] = useState<"user" | "environment">(message ? "user" : "environment");
  const [cameras, setCameras] = useState(1);
  const [mode, setMode] = useState<"photo" | "video">(message ? "video" : "photo");
  /** The call's camera and microphone, taken once (then the camera opens its own). */
  const handed = useRef(message?.stream ?? null);
  const starting = useRef(false);
  const [review, setReview] = useState<{ file: File; url: string }>();
  const maxSeconds = message?.maxSeconds ?? MAX_CAMERA_VIDEO_SECONDS;
  const [ready, setReady] = useState(false);
  const [problem, setProblem] = useState<Problem>();
  const [recording, setRecording] = useState(false);
  const [elapsed, setElapsed] = useState(0);
  const [torch, setTorch] = useState<"none" | "off" | "on">("none");
  const [silent, setSilent] = useState(false);

  const open = useCallback(async (side: "user" | "environment") => {
    stopAll(stream.current);
    stream.current = null;
    setReady(false);
    setProblem(undefined);
    try {
      const call = handed.current?.getVideoTracks().filter((track) => track.readyState === "live") ?? [];
      const feed = call.length ? new MediaStream(call) : await navigator.mediaDevices.getUserMedia({
        audio: false,
        video: { facingMode: { ideal: side }, width: { ideal: 1920 }, height: { ideal: 1080 } },
      });
      if (!video.current) { stopAll(feed); return; }
      stream.current = feed;
      video.current.srcObject = feed;
      const caps = (feed.getVideoTracks()[0]?.getCapabilities?.() ?? {}) as { torch?: boolean };
      setTorch(caps.torch ? "off" : "none");
      const list = await navigator.mediaDevices.enumerateDevices().catch(() => []);
      setCameras(Math.max(1, list.filter((device) => device.kind === "videoinput").length));
    } catch (error) {
      setProblem(problemOf(error));
    }
  }, []);

  useEffect(() => {
    if (!review) void open(facing);
  }, [facing, open, review]);
  useEffect(() => () => {
    if (holdTimer.current) clearTimeout(holdTimer.current);
    if (recorder.current) {
      recorder.current.onstop = null;
      if (recorder.current.state === "recording") recorder.current.stop();
    }
    recorder.current = null;
    stopAll(stream.current);
    stopAll(audio.current);
    stopAll(handed.current);
  }, []);
  useEffect(() => () => {
    if (review) URL.revokeObjectURL(review.url);
  }, [review]);

  useEffect(() => {
    if (!recording) return;
    const started = performance.now();
    const timer = setInterval(() => {
      const seconds = Math.floor((performance.now() - started) / 1000);
      setElapsed(seconds);
      if (seconds >= maxSeconds) finishVideo();
    }, 250);
    return () => clearInterval(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [recording]);

  function photo() {
    const source = video.current;
    if (!source || !source.videoWidth) return;
    const canvas = Object.assign(document.createElement("canvas"), { width: source.videoWidth, height: source.videoHeight });
    const context = canvas.getContext("2d");
    if (!context) return;
    // The front camera preview is mirrored; the photo is not (as in every camera app).
    context.drawImage(source, 0, 0);
    canvas.toBlob((blob) => {
      if (!blob) { setProblem("failed"); return; }
      onCapture(new File([blob], `Camera-${stamp()}.jpg`, { type: "image/jpeg" }));
      onClose();
    }, "image/jpeg", 0.92);
  }

  async function startVideo() {
    const feed = stream.current;
    if (!feed || recorder.current || starting.current || typeof MediaRecorder === "undefined") {
      if (typeof MediaRecorder === "undefined") setProblem("failed");
      return;
    }
    starting.current = true;
    // Sound is asked for only now. Refused: the video is silent, and the camera says so.
    const tracks: MediaStreamTrack[] = [...feed.getVideoTracks()];
    try {
      const callMic = handed.current?.getAudioTracks().filter((track) => track.readyState === "live") ?? [];
      const mic = callMic.length ? new MediaStream(callMic)
        : await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true }, video: false });
      if (stream.current !== feed || !video.current) { stopAll(mic); return; }
      audio.current = mic;
      tracks.push(...mic.getAudioTracks());
      setSilent(false);
    } catch {
      if (stream.current !== feed || !video.current) return;
      setSilent(true);
    } finally {
      starting.current = false;
    }
    const type = videoType();
    let next: MediaRecorder;
    try {
      next = new MediaRecorder(new MediaStream(tracks), type ? { mimeType: type, videoBitsPerSecond: 4_000_000 } : undefined);
      next.start(500);
    } catch {
      stopAll(audio.current);
      audio.current = null;
      setProblem("failed");
      return;
    }
    chunks.current = [];
    next.ondataavailable = (event) => { if (event.data.size) chunks.current.push(event.data); };
    next.onstop = () => {
      const mime = (next.mimeType || type || "video/webm").split(";")[0];
      const blob = new Blob(chunks.current, { type: mime });
      chunks.current = [];
      stopAll(audio.current);
      audio.current = null;
      recorder.current = null;
      setRecording(false);
      if (!blob.size) { setProblem("failed"); return; }
      const file = new File([blob], `Camera-${stamp()}.${mime.includes("mp4") ? "mp4" : "webm"}`, { type: mime });
      if (message) {
        stopAll(stream.current);
        stream.current = null;
        setReady(false);
        setReview({ file, url: URL.createObjectURL(file) });
      } else {
        onCapture(file);
        onClose();
      }
    };
    recorder.current = next;
    setElapsed(0);
    setRecording(true);
  }
  function finishVideo() {
    if (recorder.current?.state === "recording") recorder.current.stop();
  }

  // The shutter: a tap takes a photo (in Video mode it starts or stops a recording); holding it
  // records while pressed (Signal) and stops on release.
  function tap() {
    if (recording) finishVideo();
    else if (mode === "video") void startVideo();
    else photo();
  }
  function press(event: React.PointerEvent<HTMLButtonElement>) {
    if (event.pointerType === "mouse" && event.button !== 0) return;
    if (message || !ready || problem || recording) return;
    held.current = false;
    holdTimer.current = setTimeout(() => {
      holdTimer.current = null;
      held.current = true;
      void startVideo();
    }, HOLD_MS);
  }
  function release(event?: React.PointerEvent<HTMLButtonElement>) {
    if (message) return;
    const pending = holdTimer.current !== null;
    if (holdTimer.current) { clearTimeout(holdTimer.current); holdTimer.current = null; }
    if (held.current) { held.current = false; finishVideo(); return; }
    // Released before the hold delay: a tap (not when the pointer left or was cancelled).
    if (pending && event?.type === "pointerup" && ready && !problem) tap();
    else if (!pending && event?.type === "pointerup" && recording) tap();
  }

  async function flash() {
    const track = stream.current?.getVideoTracks()[0];
    if (!track) return;
    const next = torch === "on" ? "off" : "on";
    try {
      await track.applyConstraints({ advanced: [{ torch: next === "on" } as MediaTrackConstraintSet] });
      setTorch(next);
    } catch { setTorch("none"); }
  }

  const mirrored = facing === "user";
  return (
    <Modal aria-label={t("chats.a11yCamera")} className="chat-camera" onClose={() => { if (message || !recording) onClose(); }}>
      <div className="chat-camera-stage">
        {review ? (
          <video key="review" src={review.url} controls playsInline preload="auto" aria-label={t("chats.camVideo")} className="chat-camera-review" />
        ) : problem ? (
          <div className="chat-camera-problem" role="alert">
            <p>{t(problemText[problem])}</p>
            {problem !== "denied" && problem !== "missing" ? <button type="button" onClick={() => void open(facing)}>{t("chats.tryAgain")}</button> : null}
          </div>
        ) : (
          <video key="live" ref={video} autoPlay playsInline muted data-mirrored={mirrored || undefined}
            onLoadedData={() => setReady(true)} aria-label={t("chats.a11yCameraPreview")} />
        )}
        {recording ? <span className="chat-camera-time" role="timer" aria-label={t("chats.a11yRecordingTime")}>
          <i aria-hidden="true" />{mediaClock(elapsed)}
        </span> : null}
        {silent && recording ? <span className="chat-camera-note" role="status">{t("chats.camNoSound")}</span> : null}
      </div>
      <header>
        <button type="button" aria-label={t("chats.a11yCloseCamera")} disabled={!message && recording} onClick={onClose}>×</button>
        {torch !== "none" ? <button type="button" aria-label={t("chats.a11yFlash")} aria-pressed={torch === "on"} onClick={() => void flash()}>
          <svg viewBox="0 0 24 24" width="20" height="20" fill={torch === "on" ? "currentColor" : "none"} stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" aria-hidden="true"><path d="M13 3 5 13.5h6L10 21l8-10.5h-6z" /></svg>
        </button> : null}
      </header>
      {review ? <footer className="chat-camera-review-actions">
        <button type="button" onClick={() => setReview(undefined)}>{t("calls.retakeVideoMessage")}</button>
        <button type="button" onClick={() => { onCapture(review.file); onClose(); }}>{t("calls.useVideoMessage")}</button>
      </footer> : <footer>
        {message ? (
          <p className="chat-camera-modes chat-camera-message" role="status">{t("calls.videoMessageLimit", { seconds: maxSeconds })}</p>
        ) : (
          <div className="chat-camera-modes" role="group" aria-label={t("chats.a11yCameraMode")}>
            <button type="button" aria-pressed={mode === "photo"} disabled={recording} onClick={() => setMode("photo")}>{t("chats.camPhoto")}</button>
            <button type="button" aria-pressed={mode === "video"} disabled={recording} onClick={() => setMode("video")}>{t("chats.camVideo")}</button>
          </div>
        )}
        <div className="chat-camera-bar">
          <span className="chat-camera-side" />
          <button type="button" className="chat-camera-shutter" data-recording={recording || undefined} data-mode={mode}
            aria-label={recording ? t("chats.a11yStopRecording") : mode === "video" ? t("chats.a11yStartRecording") : t("chats.a11yTakePhoto")}
            disabled={!ready || !!problem}
            onPointerDown={press} onPointerUp={release} onPointerCancel={release} onPointerLeave={release}
            onContextMenu={(event) => event.preventDefault()}
            // Keyboard and screen readers click without a pointer press.
            onClick={(event) => { if ((message || event.detail === 0) && ready && !problem) tap(); }}><span /></button>
          <span className="chat-camera-side">
            {cameras > 1 ? <button type="button" aria-label={t("chats.a11ySwitchCamera")} disabled={recording}
              onClick={() => setFacing((side) => (side === "user" ? "environment" : "user"))}>
              <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                <path d="M4 8V5.5A1.5 1.5 0 0 1 5.5 4H9M20 16v2.5a1.5 1.5 0 0 1-1.5 1.5H15M4 4l3 3M20 20l-3-3M8 12a4 4 0 0 1 8 0 4 4 0 0 1-8 0Z" />
              </svg>
            </button> : null}
          </span>
        </div>
      </footer>}
    </Modal>
  );
}
