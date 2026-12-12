/**
 * A call transcript as one continuous list (docs/specs/voice-transcription.md "D. Calls"): the
 * synced record keeps its sections (one per stretch of transcription), but people see and export
 * one transcript with a time per line, counted from when transcription first started. Same rules
 * as Apple `CallTranscriptRecord.entries` / `CallTranscriptFile`, checked against the shared
 * vectors in frontend/tests/unit/call-transcript-file.vectors.json.
 */
import type { CallTranscriptRecord } from "#lib/types";

/** One line of the continuous transcript: who, how far into the transcript (seconds), what. */
export interface TranscriptEntry { speaker: string; seconds: number; text: string }

/** Every line of every section in time order; `seconds` from the first section's start. */
export function transcriptEntries(record: Pick<CallTranscriptRecord, "sections">): TranscriptEntry[] {
  const sections = [...record.sections].sort((a, b) => a.startedAt - b.startedAt);
  const first = sections[0]?.startedAt ?? 0;
  return sections.flatMap((section) => {
    const offset = Math.max(0, Math.round((section.startedAt - first) / 1000));
    return section.lines
      .filter((line) => line.text.trim())
      .map((line) => ({ speaker: line.speaker, seconds: offset + Math.max(0, Math.floor(line.at)), text: line.text.trim() }));
  });
}

/** "0:05", "12:03", "1:02:03". */
export function clockLabel(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60;
  const two = (n: number) => String(n).padStart(2, "0");
  return h ? `${h}:${two(m)}:${two(r)}` : `${m}:${two(r)}`;
}

/** The exported text file: a header line, a blank line, then "[0:05] Name: text" per line. */
export function transcriptFileText(header: string, entries: TranscriptEntry[], nameOf: (speaker: string) => string): string {
  const lines = entries.map((e) => `[${clockLabel(e.seconds)}] ${nameOf(e.speaker)}: ${e.text}`);
  return `${[header, "", ...lines].join("\n")}\n`;
}

/** "SocialHub call transcript 2026-12-12 14-05.txt" (local time of the first section). */
export function transcriptFileName(startedAt: number): string {
  const when = new Date(startedAt);
  const two = (n: number) => String(n).padStart(2, "0");
  const stamp = `${when.getFullYear()}-${two(when.getMonth() + 1)}-${two(when.getDate())} ${two(when.getHours())}-${two(when.getMinutes())}`;
  return `SocialHub call transcript ${stamp}.txt`; // i18n-ignore: generated file name
}

/**
 * Hands the file to the system: the share sheet where the browser can share files (phones),
 * else a download. The file is made here, from the decrypted message; nothing is uploaded.
 */
export async function saveTranscriptFile(text: string, name: string): Promise<void> {
  const file = new File([text], name, { type: "text/plain" });
  const coarse = typeof matchMedia === "function" && matchMedia("(pointer: coarse)").matches;
  if (coarse && typeof navigator.share === "function" && navigator.canShare?.({ files: [file] })) {
    try {
      await navigator.share({ files: [file] });
      return;
    } catch (error) {
      if ((error as Error)?.name === "AbortError") return;
    }
  }
  const href = URL.createObjectURL(file);
  const link = document.createElement("a");
  link.href = href;
  link.download = name;
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(href), 1000);
}
