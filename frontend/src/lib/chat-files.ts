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
/** Largest file or voice message (server `limits.chat_file_bytes`, core `MAX_CHAT_FILE`). */
export const MAX_CHAT_FILE_BYTES = 100 * 1024 * 1024;
/** Bars in a voice message's waveform. */
export const WAVEFORM_BARS = 64;
/** Longest voice message (the core accepts up to four hours; a chat note stays short). */
export const MAX_VOICE_SECONDS = 15 * 60;

export interface PreparedChatFile {
  id: string;
  kind: "audio" | "file";
  file: Blob;
  filename: string;
  mime: string;
  size: number;
  /** Voice: seconds and 0…255 bars. */
  duration?: number;
  waveform?: number[];
}

export const formatBytes = (bytes: number) =>
  bytes < 1024 ? `${bytes} B`
    : bytes < 1024 * 1024 ? `${Math.round(bytes / 1024)} KB`
    : `${(bytes / (1024 * 1024)).toFixed(bytes < 10 * 1024 * 1024 ? 1 : 0)} MB`;

/** A file chosen in the composer, ready to upload (nothing to prepare but its name). */
export function prepareChatFile(file: File): PreparedChatFile {
  if (file.size > MAX_CHAT_FILE_BYTES) throw new Error(`“${file.name}” is ${formatBytes(file.size)}. Files can be up to 100 MB.`);
  if (!file.size) throw new Error(`“${file.name}” is empty.`);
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
    ? `“${name}” is an archive. Archives can contain apps or scripts that harm your device. SocialHub can't check encrypted files. Only open it if you trust the sender and expected it.`
    : `“${name}” can run code on your device (an app, script, installer or web page). SocialHub can't check encrypted files. Only open it if you trust the sender and expected it.`;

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

/** A running recording: live level (0…1) and elapsed time; stop() returns the prepared message. */
export interface VoiceRecording {
  level(): number;
  elapsed(): number;
  stop(): Promise<PreparedChatFile>;
  cancel(): void;
}

export async function startVoice(): Promise<VoiceRecording> {
  if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === "undefined") throw new Error("This browser can't record audio.");
  const stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true } });
  const mime = voiceMime();
  const recorder = new MediaRecorder(stream, mime ? { mimeType: mime, audioBitsPerSecond: 48_000 } : undefined);
  const chunks: Blob[] = [];
  recorder.ondataavailable = (event) => { if (event.data.size) chunks.push(event.data); };
  const context = new AudioContext();
  const analyser = context.createAnalyser();
  analyser.fftSize = 512;
  context.createMediaStreamSource(stream).connect(analyser);
  const buffer = new Float32Array(analyser.fftSize);
  const started = performance.now();
  recorder.start(250);
  const release = () => { for (const track of stream.getTracks()) track.stop(); void context.close(); };
  return {
    level() {
      analyser.getFloatTimeDomainData(buffer);
      let sum = 0;
      for (const v of buffer) sum += v * v;
      return Math.min(1, Math.sqrt(sum / buffer.length) * 4);
    },
    elapsed: () => (performance.now() - started) / 1000,
    cancel() { recorder.onstop = null; if (recorder.state !== "inactive") recorder.stop(); release(); },
    stop: () => new Promise<PreparedChatFile>((resolve, reject) => {
      recorder.onstop = async () => {
        release();
        try {
          const type = (recorder.mimeType || mime || "audio/webm").split(";")[0];
          const file = new Blob(chunks, { type });
          const { duration, waveform } = await analyseVoice(file);
          const ext = type.includes("mp4") ? "m4a" : type.includes("ogg") ? "ogg" : "webm";
          resolve({ id: crypto.randomUUID(), kind: "audio", file, filename: `Voice message.${ext}`, mime: type, size: file.size,
            duration: duration && Number.isFinite(duration) ? duration : (performance.now() - started) / 1000, waveform });
        } catch (error) {
          reject(error);
        }
      };
      recorder.stop();
    }),
  };
}
