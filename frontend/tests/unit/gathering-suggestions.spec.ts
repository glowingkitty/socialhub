import { expect, test } from '@playwright/test';
import { gatheringLabel, gatheringPlaces, mergeGatheringVenue, nearestGathering, type GatheringPlace } from '../../src/lib/gathering-geo';
import type { EventItem, MeetingPlace, SpaceItem } from '../../src/lib/types';

// xHain Robotics Night, Sat 6 Dec 2026 19:00–21:00 in Berlin (UTC+1): 18:00–20:00 UTC.
const robotics = { type: 'event' as const, startsAt: '2026-12-06T19:00:00+01:00', endsAt: '2026-12-06T21:00:00+01:00' };
const at = (utc: string) => new Date(`2026-12-06T${utc}:00Z`);

test('an event is hidden until 2 h before it starts', () => {
  expect(gatheringLabel(robotics, at('15:59'))).toBeNull();
  expect(gatheringLabel(robotics, at('16:00'))).toBe('Event · starts in 2 h');
});

test('inside the 2 h before the start it says when it starts', () => {
  expect(gatheringLabel(robotics, at('16:50'))).toBe('Event · starts in 1 h');
  expect(gatheringLabel(robotics, at('17:20'))).toBe('Event · starts in 40 min');
  expect(gatheringLabel(robotics, at('17:59'))).toBe('Event · starts in 1 min');
});

test('during the event it is on now', () => {
  expect(gatheringLabel(robotics, at('18:00'))).toBe('Event · now');
  expect(gatheringLabel(robotics, at('19:59'))).toBe('Event · now');
});

test('up to 2 h after the end it says when it ended', () => {
  expect(gatheringLabel(robotics, new Date('2026-12-06T20:00:30Z'))).toBe('Event · just ended');
  expect(gatheringLabel(robotics, at('20:25'))).toBe('Event · ended 25 min ago');
  expect(gatheringLabel(robotics, at('21:00'))).toBe('Event · ended 1 h ago');
  expect(gatheringLabel(robotics, at('22:00'))).toBe('Event · ended 2 h ago');
});

test('later than 2 h after the end it is hidden', () => {
  expect(gatheringLabel(robotics, at('22:01'))).toBeNull();
  expect(gatheringLabel(robotics, new Date('2026-12-07T10:00:00Z'))).toBeNull();
});

test('an event without an end time is assumed to last 3 hours', () => {
  const open = { type: 'event' as const, startsAt: '2026-12-06T19:00:00+01:00' };
  expect(gatheringLabel(open, at('20:30'))).toBe('Event · now'); // 2.5 h after the start
  expect(gatheringLabel(open, at('21:30'))).toBe('Event · ended 30 min ago'); // assumed end 21:00 UTC
  expect(gatheringLabel(open, at('23:00'))).toBe('Event · ended 2 h ago');
  expect(gatheringLabel(open, at('23:01'))).toBeNull();
  // Without a readable start time an event is never suggested.
  expect(gatheringLabel({ type: 'event' }, at('18:00'))).toBeNull();
});

test('the same instant reads the same in any time zone offset', () => {
  const utc = { type: 'event' as const, startsAt: '2026-12-06T18:00:00Z', endsAt: '2026-12-06T20:00:00Z' };
  const tokyo = { type: 'event' as const, startsAt: '2026-12-07T03:00:00+09:00', endsAt: '2026-12-07T05:00:00+09:00' };
  for (const now of [at('15:59'), at('17:20'), at('19:00'), at('21:00'), at('22:01')]) {
    expect(gatheringLabel(utc, now)).toBe(gatheringLabel(robotics, now));
    expect(gatheringLabel(tokyo, now)).toBe(gatheringLabel(robotics, now));
  }
});

test('a space is always suggested, with its kind', () => {
  for (const now of [at('00:00'), at('19:00'), new Date('2030-01-01T00:00:00Z')]) {
    expect(gatheringLabel({ type: 'space', kind: 'Hackerspace' }, now)).toBe('Community · hackerspace');
    expect(gatheringLabel({ type: 'space' }, now)).toBe('Community');
  }
});

test('the picker suggests the closest relevant gathering: the space while its event is hidden', () => {
  const here = { latitude: 52.512781, longitude: 13.449798 };
  const event = { title: 'xHain Robotics Night', address: 'Grünberger Straße 16', latitude: 52.512781, longitude: 13.449798, spaceId: '',
    startsAt: robotics.startsAt, endsAt: robotics.endsAt } as EventItem;
  const space = { title: 'xHain hack+makespace', address: 'Grünberger Straße 16', category: 'Hackerspace', latitude: 52.5129, longitude: 13.4499 } as SpaceItem;
  const places: GatheringPlace[] = gatheringPlaces([event, space]);
  expect(places.map(({ gathering }) => gathering.type)).toEqual(['event', 'space']);

  const during = nearestGathering(here, places, at('19:00'));
  expect(during?.place.name).toBe('xHain Robotics Night');
  expect(during?.label).toBe('Event · now');

  const nextDay = nearestGathering(here, places, new Date('2026-12-07T12:00:00Z'));
  expect(nextDay?.place.name).toBe('xHain hack+makespace');
  expect(nextDay?.label).toBe('Community · hackerspace');
  expect(nextDay!.distance).toBeLessThan(300);

  expect(nearestGathering({ latitude: 52.53, longitude: 13.40 }, places, at('19:00'))).toBeNull();
});

test('a space that is also on the map is listed once, with the map venue city', () => {
  const space: MeetingPlace = { name: 'xHain Hack & Makespace', address: 'Grünberger Straße 16, Berlin', latitude: 52.5132, longitude: 13.4537, source: 'nearby' as const };
  const cafe: MeetingPlace = { name: 'Café Kreuzberg', city: 'Berlin', latitude: 52.51345, longitude: 13.45402, source: 'nearby' as const };
  const venue: MeetingPlace = { name: 'xHain Hack & Makespace', address: 'Grünberger Straße 14', city: 'Berlin', country: 'Germany', latitude: 52.51321, longitude: 13.45371, source: 'nearby' as const };
  const merged = mergeGatheringVenue(space, [cafe, venue]);
  expect(merged.found).toEqual([cafe]);
  expect(merged.gathering).toEqual({ ...space, city: 'Berlin', country: 'Germany' });
  // An event at the venue (another name) or a namesake further away keeps the map place.
  const event = { ...space, name: 'Neurodivergent Crafting Night' };
  expect(mergeGatheringVenue(event, [cafe, venue])).toEqual({ gathering: event, found: [cafe, venue] });
  const far = { ...space, latitude: 52.5142 };
  expect(mergeGatheringVenue(far, [cafe, venue]).found).toHaveLength(2);
});
