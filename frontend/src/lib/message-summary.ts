type SummaryOptions = {
  type: "key-points";
  format: "plain-text";
  length: "short";
  expectedInputLanguages?: string[];
  outputLanguage?: string;
};

interface LocalSummarizer {
  summarize(text: string, options: { signal: AbortSignal }): Promise<string>;
  destroy(): void;
}

type SummarizerAPI = {
  availability(options: SummaryOptions): Promise<string>;
  create(options: SummaryOptions & { signal: AbortSignal }): Promise<LocalSummarizer>;
};

/** Use the browser's installed on-device model. An unavailable model leaves the transcript visible. */
export async function summarizeMessage(text: string, lang: string | undefined, signal: AbortSignal): Promise<string[]> {
  const api = (globalThis as typeof globalThis & { Summarizer?: SummarizerAPI }).Summarizer;
  if (!api) return [];
  const language = lang?.split("-")[0].toLowerCase();
  const options: SummaryOptions = {
    type: "key-points", format: "plain-text", length: "short",
    ...(language ? { expectedInputLanguages: [language], outputLanguage: language } : {}),
  };
  try {
    if (await api.availability(options) !== "available" || signal.aborted) return [];
    const session = await api.create({ ...options, signal });
    try {
      const result = await session.summarize(text, { signal });
      const lines = result.split(/\r?\n/u)
        .map((line) => line.trim().replace(/^(?:[-*•]|\d+[.)])\s+/u, "").trim())
        .filter(Boolean);
      return [...new Set(lines)].slice(0, 4);
    } finally {
      session.destroy();
    }
  } catch {
    return [];
  }
}
