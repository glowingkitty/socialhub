import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import {
  acceptSummary, isSummaryEligible, summaryParagraph, summarySentences, type SummaryKind,
} from '../../src/lib/message-summary';

// Shared with SocialHubKit VoiceSummaryTests (Marco's summary rules, 14 Dec 2026).
const vectors = JSON.parse(readFileSync(new URL('./message-summary.vectors.json', import.meta.url), 'utf8')) as {
  eligible: { text: string; expect: boolean }[];
  accept: { name: string; kind: SummaryKind; source: string; output: string; expect: string | null }[];
  sentences: { kind: SummaryKind; characters: number; expect: [number, number] }[];
  fixtures: { name: string; language: string; text: string; mustNotInclude: string[] }[];
};

test('summaries start at about six lines', () => {
  for (const c of vectors.eligible) expect(isSummaryEligible(c.text), c.text.slice(0, 40)).toBe(c.expect);
});

test('only a complete, clearly shorter paragraph is kept', () => {
  expect(vectors.accept).toHaveLength(13);
  for (const c of vectors.accept) expect(acceptSummary(c.output, c.source, c.kind), c.name).toBe(c.expect);
});

test('sentence ranges for voice messages and calls', () => {
  for (const c of vectors.sentences) expect(summarySentences(c.kind, c.characters)).toEqual(c.expect);
});

test('model fixtures include a self-correction in English and German', () => {
  expect(vectors.fixtures.some((f) => f.language === 'German' && f.mustNotInclude.length > 0)).toBe(true);
  expect(vectors.fixtures.some((f) => f.language === 'English' && f.mustNotInclude.includes('16:30'))).toBe(true);
  for (const f of vectors.fixtures) expect(isSummaryEligible(f.text), f.name).toBe(true);
});

test('older call summaries with several bullets read as one paragraph', () => {
  expect(summaryParagraph([' One. ', '', 'Two.'])).toBe('One. Two.');
});
