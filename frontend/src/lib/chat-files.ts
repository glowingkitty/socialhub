/**
 * Voice messages and any other file in chats (docs/specs/chat-files.md).
 *
 * Voice: recorded with the browser's MediaRecorder (AAC in an MP4 container where available, as on
 * Safari; otherwise Opus in WebM), its waveform computed here on the sender's device and sent
 * inside the encrypted message, never the audio in the clear. Files: any type up to 100 MB,
 * encrypted and uploaded in chunks like videos (`chat_file` objects, resumable). Nothing is
 * scanned (the server can't read them); risky types get a warning before they are opened.
 * Transcripts exist only in the native apps (on-device model; the browser's speech recognition
 * would send audio away, so the web never uses it).
 */
import { t } from "./i18n";
import { formatNumber } from "./i18n/format";

/** Largest file or voice message (server `limits.chat_file_bytes`, core `MAX_CHAT_FILE`). */
export const MAX_CHAT_FILE_BYTES = 100 * 1024 * 1024;
export const MAX_DOCUMENT_BYTES = 10 * 1024 * 1024;
const DOCUMENT_EXT = /\.(pdf|doc[xmb]?|dot[xm]?|xls[xmb]?|xlt[xm]?|ppt[xm]?|pps[xm]?|pot[xm]?|csv|tsv|txt|md|markdown|rtf|od[tsp]|pages|numbers|key)$/i;
export const isDocumentFile = (name: string, mime = "") =>
  DOCUMENT_EXT.test(name) || /^(application\/(pdf|rtf|msword|vnd\.(ms-(excel|powerpoint|word)|openxmlformats|oasis\.opendocument|apple\.(pages|numbers|keynote)))|text\/(csv|plain|markdown|tab-separated-values))/.test(mime.toLowerCase());

export function chatFileSizeError(file: File): string | undefined {
  const max = isDocumentFile(file.name, file.type) ? MAX_DOCUMENT_BYTES : MAX_CHAT_FILE_BYTES;
  if (file.size > max) return t(max === MAX_DOCUMENT_BYTES ? "chats.documentFileTooLarge" : "chats.fileTooLarge", { file: file.name, size: formatBytes(file.size) });
}

/** Over the plan's size for one file. */
export const chatFileLimitText = (size: number, limit: number) => t("chats.fileOverLimit", { size: formatBytes(size), max: formatBytes(limit) });

/** Bars in a voice message's waveform. */
export const WAVEFORM_BARS = 64;
/**
 * Limit of a voice message: at 10:00 the recording stops by itself and stays as a preview,
 * ready to send (nothing is lost). The core refuses longer ones when sending and when receiving
 * (`MAX_VOICE_MS`, one second of rounding allowed); the server only sees ciphertext.
 */
export const MAX_VOICE_SECONDS = 10 * 60;
/** The timer counts down ("0:30 left") from 9:30, the last seconds before the limit. */
export const VOICE_WARN_SECONDS = 30;
/** How long the timer's accent pulse lasts after a full minute (matches the CSS animation). */
export const VOICE_PULSE_SECONDS = 1.2;

/**
 * Minute feedback (docs/specs/chat-files.md "Minute marks"): one haptic pulse at 1:00, two at
 * 2:00, three at 3:00 and so on, with the timer pulsing at the same moment. Returns the minute
 * reached when `elapsed` crossed a full minute since `previous` (the latest one if several
 * passed at once), else null. No mark at the limit itself: the recording stops there.
 */
export function voiceMinuteMark(previous: number, elapsed: number): number | null {
  const minute = Math.floor(elapsed / 60);
  if (minute < 1 || minute <= Math.floor(previous / 60) || elapsed >= MAX_VOICE_SECONDS) return null;
  return minute;
}
/** The minute whose pulse the timer shows right now (the first moments after a full minute). */
export function voicePulseMinute(elapsed: number): number | null {
  const minute = Math.floor(elapsed / 60);
  return minute >= 1 && elapsed < MAX_VOICE_SECONDS && elapsed - minute * 60 < VOICE_PULSE_SECONDS ? minute : null;
}
/** `navigator.vibrate` pattern for a minute mark: `minute` short pulses, 180 ms apart. */
export function voiceMinutePattern(minute: number): number[] {
  const out: number[] = [];
  for (let i = 0; i < minute; i++) out.push(...(i ? [140, 40] : [40]));
  return out;
}
/** Buzz where the browser supports it (it follows the device's own vibration settings). */
export function voiceMinuteHaptic(minute: number) {
  if (typeof navigator !== "undefined" && typeof navigator.vibrate === "function") {
    try { navigator.vibrate(voiceMinutePattern(minute)); } catch { /* not allowed here */ }
  }
}

export interface PreparedChatFile {
  id: string;
  kind: "audio" | "file";
  file: Blob;
  filename: string;
  mime: string;
  size: number;
  thumbnail?: Blob;
  pages?: number; summary?: string[];
  /** Voice: seconds and 0…255 bars. */
  duration?: number;
  waveform?: number[];
  /** Voice: long pauses without speech were shortened on the sender's device (voice-pauses.ts). */
  pausesRemoved?: boolean;
}

export const formatBytes = (bytes: number) => {
  if (bytes < 1024) return t("chats.bytesB", { size: formatNumber(bytes) });
  if (bytes < 1024 * 1024) return t("chats.bytesKB", { size: formatNumber(Math.round(bytes / 1024)) });
  const digits = bytes < 10 * 1024 * 1024 ? 1 : 0;
  return t("chats.bytesMB", { size: formatNumber(bytes / (1024 * 1024), { minimumFractionDigits: digits, maximumFractionDigits: digits }) });
};

/** A file chosen in the composer, ready to upload (nothing to prepare but its name). */
export function prepareChatFile(file: File): PreparedChatFile {
  const limitError = chatFileSizeError(file);
  if (limitError) throw new Error(limitError);
  if (!file.size) throw new Error(t("chats.fileEmpty", { file: file.name }));
  const filename = file.name.replace(/[\\/:*?"<>|\u0000-\u001f]/g, "").trim().slice(0, 120) || "file";
  return { id: crypto.randomUUID(), kind: "file", file, filename, mime: file.type || mimeFromName(filename), size: file.size };
}

const MIME: Record<string, string> = {
  pdf: "application/pdf", zip: "application/zip", txt: "text/plain", csv: "text/csv", doc: "application/msword",
  docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document", xls: "application/vnd.ms-excel",
  xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", pptx: "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  mp3: "audio/mpeg", m4a: "audio/mp4", wav: "audio/wav", json: "application/json",
};
export const mimeFromName = (name: string) => MIME[name.split(".").pop()?.toLowerCase() ?? ""] ?? "application/octet-stream";

/** Apps, scripts and installers, and archives that may hold them: opened only after a warning. */
const RISKY = /\.(exe|msi|msix|bat|cmd|com|scr|pif|cpl|ps1|psm1|vbs|vbe|js|jse|wsf|wsh|hta|lnk|reg|sh|bash|zsh|command|tool|app|dmg|pkg|mpkg|apk|aab|ipa|jar|deb|rpm|appimage|run|bin|elf|dll|so|dylib|py|pl|rb|php|html?|svg|xhtml|docm|xlsm|pptm|iso|img|zip|rar|7z|tar|gz|tgz|bz2|xz|cab)$/i;
const ARCHIVE = /\.(zip|rar|7z|tar|gz|tgz|bz2|xz|cab|iso|img)$/i;
export function riskyFile(name: string): null | "app" | "archive" {
  if (!RISKY.test(name)) return null;
  return ARCHIVE.test(name) ? "archive" : "app";
}
export const riskyWarning = (name: string) =>
  riskyFile(name) === "archive"
    ? t("chats.riskyArchive", { file: name })
    : t("chats.riskyApp", { file: name });

/** What a file bubble shows as its icon. */
export function fileKind(name: string, mime = ""): "pdf" | "doc" | "sheet" | "slides" | "archive" | "audio" | "code" | "file" {
  const ext = name.split(".").pop()?.toLowerCase() ?? "";
  if (ext === "pdf" || mime === "application/pdf") return "pdf";
  if (ARCHIVE.test(name)) return "archive";
  if (/^(docx?|odt|rtf|txt|md|pages)$/.test(ext)) return "doc";
  if (/^(xlsx?|ods|csv|numbers)$/.test(ext)) return "sheet";
  if (/^(pptx?|odp|key)$/.test(ext)) return "slides";
  if (/^audio\//.test(mime) || /^(mp3|m4a|wav|ogg|flac|aac)$/.test(ext)) return "audio";
  if (RISKY.test(name)) return "code";
  return "file";
}
export const isPdf = (name = "", mime = "") => mime === "application/pdf" || /\.pdf$/i.test(name);

// ---- voice -------------------------------------------------------------------------------------

/** 0…255 bars of the loudest sample in each slice, scaled to the loudest slice. */
export function waveformOf(samples: Float32Array, bars = WAVEFORM_BARS): number[] {
  const out: number[] = [];
  const step = Math.max(1, Math.floor(samples.length / bars));
  for (let i = 0; i < bars; i++) {
    let peak = 0;
    for (let j = i * step; j < Math.min(samples.length, (i + 1) * step); j++) peak = Math.max(peak, Math.abs(samples[j]));
    out.push(peak);
  }
  const max = Math.max(...out, 1e-6);
  return out.map((v) => Math.round(Math.min(1, v / max) * 255));
}

/**
 * The waveform resampled to `count` bars (the loudest of each slice), so it fits the space it has
 * instead of being cut off or squeezed to nothing. Apple: `ChatFilesLogic.fit`.
 */
export function fitBars(bars: readonly number[], count: number): number[] {
  if (!bars.length || count <= 0) return [];
  if (count >= bars.length) return [...bars];
  const out: number[] = [];
  for (let i = 0; i < count; i++) {
    const start = Math.floor((i * bars.length) / count);
    const end = Math.max(start + 1, Math.floor(((i + 1) * bars.length) / count));
    out.push(Math.max(...bars.slice(start, end)));
  }
  return out;
}

/** Decode a recording on this device: its length and waveform. */
export async function analyseVoice(blob: Blob): Promise<{ duration: number; waveform: number[] }> {
  const context = new AudioContext();
  try {
    const audio = await context.decodeAudioData(await blob.arrayBuffer());
    return { duration: audio.duration, waveform: waveformOf(audio.getChannelData(0)) };
  } finally {
    void context.close();
  }
}

/** The recorder's format: AAC (MP4) where the browser has it, else Opus (WebM). */
export function voiceMime() {
  const options = ["audio/mp4;codecs=mp4a.40.2", "audio/mp4", "audio/webm;codecs=opus", "audio/ogg;codecs=opus", "audio/webm"];
  return options.find((type) => typeof MediaRecorder !== "undefined" && MediaRecorder.isTypeSupported(type)) ?? "";
}

/**
 * A running recording: live level (0…1), the recorded time (pauses not counted), pause/resume,
 * and stop() returning the prepared message. `chunks()` is what was recorded so far (the draft
 * kept on the device in case the page closes, voice-session.ts).
 */
export interface VoiceRecording {
  mime: string;
  level(): number;
  elapsed(): number;
  paused(): boolean;
  pause(): void;
  resume(): void;
  chunks(): Blob[];
  snapshot(): Promise<Blob | null>;
  stop(): Promise<PreparedChatFile>;
  cancel(): void;
}

export interface VoiceOptions {
  /** New audio arrived (every quarter second while recording). */
  onData?: () => void;
  /**
   * The browser took the microphone away (another app, a locked screen, Safari in the
   * background): the recording pauses so the message has no silent gap; it can be resumed.
   */
  onInterrupted?: () => void;
  /**
   * An already open microphone to record from (a call's, when "Leave a voice message" ends an
   * unanswered call): recording starts at once, without asking the browser again. Its tracks are
   * stopped with the recording, like the recorder's own.
   */
  stream?: MediaStream | null;
}

/** Recorded audio as a message: length and waveform decoded on this device. */
export async function prepareVoice(chunks: Blob[], mime: string, fallbackSeconds: number): Promise<PreparedChatFile> {
  const type = (mime || "audio/webm").split(";")[0];
  const file = new Blob(chunks, { type });
  const { duration, waveform } = await analyseVoice(file);
  const ext = type.includes("mp4") ? "m4a" : type.includes("ogg") ? "ogg" : "webm";
  // i18n-ignore: a file name stored with the message, not UI text
  return { id: crypto.randomUUID(), kind: "audio", file, filename: `Voice message.${ext}`, mime: type, size: file.size,
    duration: duration && Number.isFinite(duration) ? duration : fallbackSeconds, waveform };
}

export async function startVoice(options: VoiceOptions = {}): Promise<VoiceRecording> {
  if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === "undefined") throw new Error(t("chats.recordUnsupported"));
  const handed = options.stream?.getAudioTracks().filter((track) => track.readyState === "live") ?? [];
  const stream = handed.length ? new MediaStream(handed)
    : await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true } });
  // Whatever fails from here on gives the microphone back.
  try { return recordVoice(stream, options); }
  catch (error) { for (const track of stream.getTracks()) track.stop(); throw error; }
}

/** Longest wait for the browser's "stopped"; then what was recorded so far is used. */
const STOP_WAIT_MS = 5000;

function recordVoice(stream: MediaStream, options: VoiceOptions): VoiceRecording {
  const mime = voiceMime();
  const recorder = new MediaRecorder(stream, mime ? { mimeType: mime, audioBitsPerSecond: 48_000 } : undefined);
  const chunks: Blob[] = [];
  recorder.ondataavailable = (event) => { if (event.data.size) { chunks.push(event.data); options.onData?.(); } };
  const context = new AudioContext();
  const analyser = context.createAnalyser();
  analyser.fftSize = 512;
  context.createMediaStreamSource(stream).connect(analyser);
  const buffer = new Float32Array(analyser.fftSize);
  const started = performance.now();
  let pausedAt: number | null = null;
  let pausedTotal = 0;
  const elapsed = () => (performance.now() - started - pausedTotal - (pausedAt === null ? 0 : performance.now() - pausedAt)) / 1000;
  recorder.start(250);
  const release = () => {
    for (const track of stream.getTracks()) track.stop();
    if (context.state !== "closed") void context.close();
  };
  const pause = () => {
    if (recorder.state !== "recording") return;
    recorder.pause();
    pausedAt = performance.now();
  };
  for (const track of stream.getAudioTracks()) {
    track.addEventListener("mute", () => { if (recorder.state === "recording") { pause(); options.onInterrupted?.(); } });
    track.addEventListener("ended", () => { if (recorder.state === "recording") { pause(); options.onInterrupted?.(); } });
  }
  return {
    mime: recorder.mimeType || mime,
    level() {
      if (pausedAt !== null) return 0;
      analyser.getFloatTimeDomainData(buffer);
      let sum = 0;
      for (const v of buffer) sum += v * v;
      return Math.min(1, Math.sqrt(sum / buffer.length) * 4);
    },
    elapsed,
    paused: () => recorder.state === "paused",
    pause,
    resume() {
      if (recorder.state !== "paused") return;
      if (stream.getAudioTracks().some((track) => track.readyState === "ended")) throw new Error(t("chats.micTurnedOff"));
      recorder.resume();
      if (pausedAt !== null) pausedTotal += performance.now() - pausedAt;
      pausedAt = null;
    },
    chunks: () => chunks.slice(),
    snapshot: () => new Promise<Blob | null>((resolve) => {
      if (recorder.state === "inactive") { resolve(null); return; }
      // Flush the encoder while retaining the same stream and container for resume.
      recorder.addEventListener("dataavailable", () => {
        resolve(new Blob(chunks, { type: (recorder.mimeType || mime).split(";")[0] }));
      }, { once: true });
      recorder.requestData();
    }),
    cancel() { recorder.onstop = null; if (recorder.state !== "inactive") recorder.stop(); release(); },
    stop: () => new Promise<PreparedChatFile>((resolve, reject) => {
      const seconds = elapsed();
      // Safari may have ended the recorder itself (another app took the microphone), or never say so.
      const timer = setTimeout(() => void finished(), STOP_WAIT_MS);
      const finished = async () => {
        clearTimeout(timer);
        recorder.onstop = null;
        release();
        try {
          resolve(await prepareVoice(chunks, recorder.mimeType || mime, seconds));
        } catch (error) {
          reject(error);
        }
      };
      recorder.onstop = finished;
      if (recorder.state === "inactive") void finished();
      else recorder.stop();
    }),
  };
}
