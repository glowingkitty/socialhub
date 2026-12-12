import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import {
  toggleAction,
  transcribeIdle,
  transcribeOn,
  transcribeStatusText,
  transcribeStep,
  transcribing,
  transcriberOf,
  type Transcribe,
  type TranscribeEvent,
} from '../../src/lib/calls/transcribe';

interface Step { event: TranscribeEvent; status: string; sections: number; ended: string | null; transcribing: boolean; notice?: string; transcriber?: string | null; action?: string | null }
interface Case { name: string; participants: string[]; me: string; caps?: Record<string, { level: number; power: number }>; steps: Step[] }
const vectors: { cases: Case[] } = JSON.parse(readFileSync(new URL('./call-transcribe.vectors.json', import.meta.url), 'utf8'));

test.describe('call transcription consent (shared vectors, same as Apple CallTranscribeTests)', () => {
  for (const c of vectors.cases) {
    test(c.name, () => {
      let state = transcribeIdle(c.participants);
      for (const [by, cap] of Object.entries(c.caps ?? {})) state = transcribeStep(state, { type: 'cap', by, ...cap }, c.me).state;
      c.steps.forEach((step, index) => {
        const next = transcribeStep(state, step.event, c.me);
        const where = `${c.name} · step ${index + 1} (${JSON.stringify(step.event)})`;
        expect(next.state.status, where).toBe(step.status);
        expect(next.state.sections, where).toBe(step.sections);
        expect(next.ended, where).toBe(step.ended);
        expect(transcribing(next.state, c.me), where).toBe(step.transcribing);
        if (step.notice) expect(`${next.state.notice?.kind}:${next.state.notice?.by}`, where).toBe(step.notice);
        if (step.transcriber !== undefined) expect(transcriberOf(next.state), where).toBe(step.transcriber);
        if (step.action !== undefined) expect(toggleAction(next.state, false), where).toBe(step.action);
        state = next.state;
      });
    });
  }
});

test('two devices exchanging the same signals agree; the glow shows on both', () => {
  // Every signal goes to everyone in the call, the sender's own device applies it too.
  let a = transcribeIdle(['a', 'b']);
  let b = transcribeIdle(['a', 'b']);
  const both = (event: TranscribeEvent) => {
    a = transcribeStep(a, event, 'a').state;
    b = transcribeStep(b, event, 'b').state;
  };
  both({ type: 'cap', by: 'a', level: 2, power: 1 });
  both({ type: 'cap', by: 'b', level: 1, power: 2 });
  both({ type: 'request', by: 'a', section: 's1' });
  expect([a.status, b.status]).toEqual(['asking', 'asked']);
  expect(transcribeOn(a) || transcribeOn(b)).toBe(false);
  both({ type: 'allow', by: 'b', section: 's1' });
  expect([transcribeOn(a), transcribeOn(b)]).toEqual([true, true]);
  expect([transcribing(a, 'a'), transcribing(b, 'b')]).toEqual([true, false]);
  both({ type: 'stop', by: 'b', section: 's1' });
  expect([a.sections, b.sections]).toEqual([1, 1]);
});

test('the toggle: web (cannot transcribe) can answer and stop but not start', () => {
  const idle = transcribeIdle(['a', 'b']);
  expect(toggleAction(idle, false)).toBeNull();
  expect(toggleAction(idle, true)).toBe('request');
  const asked = transcribeStep(idle, { type: 'request', by: 'a', section: 's1' }, 'b').state;
  expect(toggleAction(asked, false)).toBe('decline');
  const active = transcribeStep(asked, { type: 'allow', by: 'b', section: 's1' }, 'b').state;
  expect(toggleAction(active, false)).toBe('stop');
});

test('status lines', () => {
  const name = (p: string) => (p === 'b' ? 'You' : 'Lena');
  let t: Transcribe = transcribeStep(transcribeIdle(['a', 'b']), { type: 'cap', by: 'a', level: 4, power: 2 }, 'b').state;
  expect(transcribeStatusText(t, 'b', name)).toBeNull();
  t = transcribeStep(t, { type: 'request', by: 'a', section: 's1' }, 'b').state;
  expect(transcribeStatusText(t, 'b', name)).toContain('Lena wants to transcribe this call');
  t = transcribeStep(t, { type: 'allow', by: 'b', section: 's1' }, 'b').state;
  expect(transcribeStatusText(t, 'b', name)).toBe('Transcribing on Lena’s device · AI summary at the end');
  const native = transcribeStep(t, { type: 'cap', by: 'a', level: 2, power: 2 }, 'b').state;
  expect(transcribeStatusText(native, 'b', name)).toBe('Transcribing on Lena’s device · AI summary added later');
  const rough = transcribeStep(t, { type: 'cap', by: 'a', level: 0, power: 2 }, 'b');
  const browser = transcribeStep(rough.state, { type: 'cap', by: 'b', level: 1, power: 2 }, 'b').state;
  expect(transcribeStatusText(browser, 'b', name)).toBe('Transcribing on your device · rough browser transcript, AI summary added later');
  t = transcribeStep(t, { type: 'stop', by: 'b', section: 's1' }, 'b').state;
  expect(transcribeStatusText(t, 'b', name)).toBe('You stopped transcription · what was transcribed is kept');
  const asking = transcribeStep(transcribeIdle(['a', 'b']), { type: 'request', by: 'b', section: 's2' }, 'b').state;
  expect(transcribeStatusText(asking, 'b', name)).toBe('Waiting for Lena to allow transcription…');
  const declined = transcribeStep(asking, { type: 'decline', by: 'a', section: 's2' }, 'b').state;
  expect(transcribeStatusText(declined, 'b', name)).toBe('Lena declined transcription');
});

test('transcript lines: one line per speaker turn, split at pauses over 1.6 s, speakers by stream', async () => {
  const { transcriptLines } = await import('../../src/lib/calls/call-transcriber');
  const lines = transcriptLines([
    { speaker: 'lena', text: 'Are', start: 0.2, end: 0.4 },
    { speaker: 'me', text: 'Yes,', start: 2.4, end: 2.6 },
    { speaker: 'lena', text: 'we on?', start: 0.5, end: 1.0 },
    { speaker: 'sam', text: 'Me too.', start: 2.7, end: 3.1 },
    { speaker: 'me', text: 'later', start: 6.0, end: 6.4 },
    { speaker: 'me', text: ' ', start: 7, end: 7.1 },
  ]);
  expect(lines).toEqual([
    { speaker: 'lena', at: 0, text: 'Are we on?' },
    { speaker: 'me', at: 2, text: 'Yes,' },
    { speaker: 'sam', at: 2, text: 'Me too.' },
    { speaker: 'me', at: 6, text: 'later' },
  ]);
});
