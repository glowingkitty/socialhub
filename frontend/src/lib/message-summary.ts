// On-device summaries of voice messages, long texts and calls (Marco, 14 Dec 2026).
// The same rules as SocialHubKit `VoiceSummary` (Swift), checked by tests/unit/message-summary.vectors.json.

/** `voice` covers voice and text messages; `document` a PDF. */
export type SummaryKind = "voice" | "call" | "document";

/** About six lines in a chat bubble: shorter texts show in full, never summarised. */
export const MINIMUM_CHARACTERS = 280;
export const MINIMUM_WORDS = 50;
/** A summary must be clearly shorter than the original: at most 40 % of its characters. */
export const MAXIMUM_SHARE = 0.4;
const length = (text: string) => Array.from(text).length;

export function isSummaryEligible(text: string): boolean {
  const trimmed = text.trim();
  if (!trimmed) return false;
  return length(trimmed) >= MINIMUM_CHARACTERS || trimmed.split(/\s+/u).length >= MINIMUM_WORDS;
}

/** The sentence limit applies to every source. */
export function summarySentences(_kind: SummaryKind, _sourceCharacters: number): [number, number] {
  return [1, 2];
}

/** The model's output as one complete paragraph, or null when it is not usable (then retry once, else no summary). */
export function acceptSummary(output: string, source: string, kind: SummaryKind): string | null {
  const lines = output.split(/\r?\n/u).map((line) => line.trim()).filter(Boolean);
  if (!isSummaryEligible(source) || !lines.length || lines.some((line) => /^([-*•–]|\d{1,2}[.)])\s/u.test(line))) return null;
  let text = lines.join(" ").split(/\s+/u).join(" ");
  text = text.replace(/^(summary|zusammenfassung|resumen|résumé)\s*:\s*/iu, "");
  text = text.replace(/^["“”„']+|["“”„']+$/gu, "");
  if (length(text) < 12 || text.includes("…") || text.includes("...") || !/[.!?。！？]["”»’)]?$/u.test(text)) return null;
  const trimmedSource = source.trim();
  if (length(text) > MAXIMUM_SHARE * length(trimmedSource)) return null;
  const found = text.match(/[.!?。！？]+["”»’)]?(\s|$)/gu)?.length ?? 0;
  if (found > summarySentences(kind, length(trimmedSource))[1]) return null;
  const numbers = (value: string) => value.match(/\p{Nd}+(?:[.:,/]\p{Nd}+)*/gu) ?? [];
  const sourceNumbers = new Set(numbers(trimmedSource));
  if (numbers(text).some((number) => !sourceNumbers.has(number))) return null;
  return text;
}

/** Stored call summaries are a list: new ones hold one paragraph; older ones several bullets, shown as one. */
export function summaryParagraph(items: readonly string[]): string {
  return items.map((item) => item.trim()).filter(Boolean).join(" ");
}

/** Summary companions belong to the original message or call, including in the sealed chat-list preview. */
export function lastPreviewMessage(messages: readonly import("./types").Message[], includeUploads = true) {
  for (let index = messages.length - 1; index >= 0; index--) {
    const message = messages[index];
    if ((includeUploads || !message.upload) && !message.messageSummary && !message.callSummary) return message;
  }
}

/** The shared summaries of a chat by `target/part`: the latest made with "Summarize again", else the first one. */
export function sharedSummaries(messages: readonly import("./types").Message[]): Map<string, import("./types").MessageSummaryRecord> {
  const chosen = new Map<string, import("./types").MessageSummaryRecord>();
  for (const message of messages) {
    const summary = message.messageSummary;
    if (!summary || summary.model === "apple" || message.deleted) continue;
    const key = `${summary.target}/${summary.part}`;
    if (!chosen.has(key) || summary.again) chosen.set(key, summary);
  }
  return chosen;
}
