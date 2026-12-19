import { expect, test } from '@playwright/test';
import * as C from '../../src/lib/catch-up';
import * as P from '../../src/lib/photo-questions';
import type { Person } from '../../src/lib/types';

// Routine photo questions (lib/photo-questions.ts): never at night, within the catch-up cap, and the
// context comes from this device. Apple: SocialHubKit PhotoQuestionsTests.swift (same cases).

// Friday 18 Dec 2026, local times.
const at = (hour: number, day = 18) => new Date(2026, 11, day, hour);
const sec = (date: Date) => Math.floor(date.getTime() / 1000);
const alex: Person = {
  id: 'acct:alex', name: 'Alex Example', handle: 'alex', location: '', tagline: '', about: '', avatar: '', cover: '',
  connected: true, following: false, mutual: 0, interests: [],
};

test('never at night: 21:00 to 08:00 local time', () => {
  for (const hour of [21, 23, 0, 3, 7]) expect(P.isQuietHour(at(hour))).toBe(true);
  for (const hour of [8, 12, 18, 20]) expect(P.isQuietHour(at(hour))).toBe(false);
  expect(P.mayShow('alex', C.newState(), at(22))).toBe(false);
  expect(P.mayShow('alex', C.newState(), at(10))).toBe(true);
});

test('it shares the catch-up cap: two a week, never on a day with another nudge', () => {
  const full = C.newState();
  C.noteNudged(full, 'acct:a', sec(at(10, 14)), sec(at(10, 14)));
  C.noteNudged(full, 'acct:b', sec(at(10, 15)), sec(at(10, 15)));
  expect(P.mayShow('alex', full, at(10))).toBe(false);

  const today = C.newState();
  C.noteNudged(today, 'acct:a', sec(at(9)), sec(at(9)));
  expect(P.mayShow('alex', today, at(10))).toBe(false);
  expect(P.mayShow('alex', today, at(10, 19))).toBe(true);

  // Already shown this week: it stays even when the week is full now.
  const shown = C.newState();
  C.noteNudged(shown, P.markKey('acct:alex'), sec(at(9, 15)), sec(at(9, 15)));
  C.noteNudged(shown, 'acct:a', sec(at(10, 16)), sec(at(10, 16)));
  expect(P.mayShow('acct:alex', shown, at(10))).toBe(true);
  expect(C.nudgesInWeek(at(10), shown)).toBe(2);
});

test('the words say it is routine and name who and where you met', () => {
  const met = P.contextOf(alex, { name: 'Café Linde', date: '2026-12-10', source: 'typed' });
  expect(met).toMatchObject({ name: 'Alex', place: 'Café Linde' });
  expect(P.questionText(met, at(10))).toBe("Just a routine check, nothing's wrong. You met Alex at Café Linde last week. Does this photo look like them?");
  expect(P.questionText({ name: 'Alex' }, at(10))).toBe("Just a routine check, nothing's wrong. You met Alex in person. Does this photo look like them?");
  expect(P.questionText({ name: 'Alex', place: 'Café Linde' }, at(10))).toContain('You met Alex at Café Linde.');
  expect(P.questionText({ name: '' }, at(10))).toBe("Just a routine check, nothing's wrong. Does this photo look like the person you met?");
  expect(P.explainerText(met)).toContain("It doesn't mean anyone was reported or that anything is wrong with Alex.");
  expect(P.contextOf({ ...alex, privateName: 'Lexi Friend' }).name).toBe('Lexi');
});

test('the first offered question for someone this device knows', () => {
  const offered = [{ person: 'unknown', check_id: 'c1' }, { person: 'alex', check_id: 'c2' }];
  expect(P.nextQuestion(offered, C.newState(), at(10), (p) => p === 'alex')?.check_id).toBe('c2');
  expect(P.nextQuestion(offered, C.newState(), at(22), () => true)).toBeNull();
});
