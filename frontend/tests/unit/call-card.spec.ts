import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { callCardBody, callCardHeaderParts, chatEntries, SUMMARY_WAIT_MS } from '../../src/lib/calls/call-card';
import type { CallRecord, Message } from '../../src/lib/types';

interface VMessage {
  id: string; at: number; text?: string; call?: CallRecord;
  transcript?: { media: 'audio' | 'video'; call: string; rough?: boolean; lines: string[] };
  summary?: { call: string };
}
interface VEntry { message?: string; card?: string; started?: string; ended?: string; transcript?: string; summary?: string; body?: string; startedAt?: number; seconds?: number | null; outgoing?: boolean; header?: string }
interface Case { name: string; now: number; messages: VMessage[]; expect: VEntry[] }
const vectors: { time: string; cases: Case[] } = JSON.parse(readFileSync(new URL('./call-card.vectors.json', import.meta.url), 'utf8'));

/** The vector's compact message as the app's message. */
export function message(m: VMessage): Message {
  const base: Message = { id: m.id, authorId: 'me', text: m.text ?? '', time: '', sentAt: new Date(m.at).toISOString() };
  if (m.call) base.call = m.call;
  if (m.transcript) {
    base.callTranscript = {
      media: m.transcript.media, call: m.transcript.call, ...(m.transcript.rough ? { rough: true } : {}),
      sections: [{ startedAt: m.at - 60_000, seconds: 60, lines: m.transcript.lines.map((text, i) => ({ speaker: i % 2 ? 'me' : 'lena', at: i * 3, text })) }],
    };
  }
  if (m.summary) base.callSummary = { call: m.summary.call, bullets: ['A point'], model: 'gemma-4-e2b' };
  return base;
}
// English titles and lengths (the app's are `calls.*` texts, checked in the component spec).
const title = (video: boolean, group: boolean) => `${group ? 'Group ' + (video ? 'video' : 'voice') : video ? 'Video' : 'Voice'} call`;
const duration = (s: number) => (s < 60 ? `${s} s` : s % 60 ? `${Math.floor(s / 60)} min ${s % 60} s` : `${s / 60} min`);

test.describe('one call card per call (shared vectors, same as Apple CallCardsTests)', () => {
  for (const c of vectors.cases) {
    test(c.name, () => {
      const entries = chatEntries(c.messages.map(message));
      const got: VEntry[] = entries.map((e) => e.kind === 'message' ? { message: e.message.id } : {
        card: e.card.id,
        ...(e.card.started ? { started: e.card.started.id } : {}),
        ...(e.card.ended ? { ended: e.card.ended.id } : {}),
        ...(e.card.transcript ? { transcript: e.card.transcript.id } : {}),
        ...(e.card.summary ? { summary: e.card.summary.id } : {}),
        body: callCardBody(e.card, c.now),
        startedAt: e.card.startedAt ?? undefined,
        seconds: e.card.seconds,
        outgoing: e.card.outgoing,
        header: callCardHeaderParts(e.card, vectors.time, title, duration).join(' · '),
      });
      expect(got).toEqual(c.expect);
    });
  }
  test('Summarising… lasts two minutes', () => {
    expect(SUMMARY_WAIT_MS).toBe(120_000);
  });
});
