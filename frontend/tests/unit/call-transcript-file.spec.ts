import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { clockLabel, transcriptEntries, transcriptFileText, type TranscriptEntry } from '../../src/lib/calls/transcript-view';
import type { CallTranscriptSection } from '../../src/lib/types';

interface Case { name: string; header: string; names: Record<string, string>; sections: CallTranscriptSection[]; entries: TranscriptEntry[]; file: string }
const vectors: { cases: Case[] } = JSON.parse(readFileSync(new URL('./call-transcript-file.vectors.json', import.meta.url), 'utf8'));

test.describe('call transcript as one list and its file (shared vectors, same as Apple CallTranscriptFileTests)', () => {
  for (const c of vectors.cases) {
    test(c.name, () => {
      const entries = transcriptEntries({ sections: c.sections });
      expect(entries).toEqual(c.entries);
      expect(transcriptFileText(c.header, entries, (s) => c.names[s] ?? s)).toBe(c.file);
    });
  }
  test('clock labels', () => {
    expect([0, 5, 59, 60, 723, 3600, 3723].map(clockLabel)).toEqual(['0:00', '0:05', '0:59', '1:00', '12:03', '1:00:00', '1:02:03']);
  });
});
