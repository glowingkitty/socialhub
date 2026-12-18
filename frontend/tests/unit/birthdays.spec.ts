import { expect, test } from '@playwright/test';
import { dayIn, isBirthday, occasions, reminders, shouldBook, turning, validDay, type BirthdayPerson } from '../../src/lib/birthdays';

const at = (y: number, m: number, d: number, h = 7) => new Date(y, m - 1, d, h);

test('days validate like the core: leap day only in a leap year, no stray keys', () => {
  for (const ok of [{ m: 3, d: 14 }, { m: 2, d: 29 }, { m: 2, d: 29, y: 2000 }]) expect(validDay(ok)).toBe(true);
  for (const bad of [{ m: 2, d: 30 }, { m: 4, d: 31 }, { m: 13, d: 1 }, { m: 2, d: 29, y: 2001 }, { m: 1, d: 1, y: 1800 }, { m: 1, d: 1, x: 1 }, null, 'x'])
    expect(validDay(bad)).toBe(false);
});

test('29 Feb is celebrated on 28 Feb in a non-leap year and on 29 Feb in a leap year', () => {
  const leapling = { m: 2, d: 29, y: 1996 };
  expect(dayIn(leapling, 2027)).toEqual({ m: 2, d: 28 });
  expect(dayIn(leapling, 2028)).toEqual({ m: 2, d: 29 });
  expect(isBirthday(leapling, { y: 2027, m: 2, d: 28 })).toBe(true);
  expect(isBirthday(leapling, { y: 2027, m: 3, d: 1 })).toBe(false);
  expect(isBirthday(leapling, { y: 2028, m: 2, d: 28 })).toBe(false);
  expect(isBirthday(leapling, { y: 2028, m: 2, d: 29 })).toBe(true);
  expect(turning(leapling, { y: 2028, m: 2, d: 29 })).toBe(32);
  expect(turning({ m: 1, d: 1 }, { y: 2028, m: 1, d: 1 })).toBeNull();
});

const people: BirthdayPerson[] = [
  { key: 'p-alex', name: 'Alex', day: { m: 12, d: 18 } },
  { key: 'contact:sam', name: 'Sam', day: { m: 12, d: 18, y: 1990 } },
  { key: 'p-alex', name: 'Alex', day: { m: 12, d: 18 } },
  { key: 'p-lee', name: 'Lee', day: { m: 12, d: 19 } },
];

test('one reminder per person on the day, in the morning, with a stable id', () => {
  const list = reminders(people, at(2026, 12, 18), true);
  expect(list.map((r) => r.key)).toEqual(['contact:sam', 'p-alex']);
  expect(list[1].name).toBe('Alex');
  expect(list[1].at).toEqual(at(2026, 12, 18, 9));
  expect(list[1].id).toBe('birthday.p-alex.2026');
  // Re-planning later the same day, or on another device, gives the same ids.
  expect(reminders(people, at(2026, 12, 18, 22), true).map((r) => r.id)).toEqual(list.map((r) => r.id));
});

test('the switch turns everything off; only the booking device books', () => {
  expect(reminders(people, at(2026, 12, 18), false)).toEqual([]);
  expect(shouldBook(true, true)).toBe(true);
  expect(shouldBook(false, true)).toBe(false);
  expect(shouldBook(true, false)).toBe(false);
});

test('a birthday reminder takes the catch-up nudge slot of that person that day', () => {
  expect(occasions(people, at(2026, 12, 18), true)).toEqual([
    { key: 'contact:sam', day: '2026-12-18' },
    { key: 'p-alex', day: '2026-12-18' },
  ]);
  expect(occasions(people, at(2026, 12, 18), false)).toEqual([]);
});
