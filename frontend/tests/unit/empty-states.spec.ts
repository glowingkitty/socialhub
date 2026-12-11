import { expect, test } from '@playwright/test';
import { gatheringEmptyText } from '../../src/lib/empty-states';
import { listingAttribution } from '../../src/lib/listing-attribution';

// Empty lists: "match your search" only while a search, interest or filter narrows the list.
test('empty texts depend on an active search or filter', () => {
  const none = { search: '', filter: 'all' as const, interests: [] };
  expect(gatheringEmptyText('event', none)).toBe('There are no events yet.');
  expect(gatheringEmptyText('space', none)).toBe('There are no communities yet.');
  expect(gatheringEmptyText('event', { ...none, search: '   ' })).toBe('There are no events yet.');
  expect(gatheringEmptyText('event', { ...none, search: 'xyz' })).toBe('No events match your search.');
  expect(gatheringEmptyText('space', { ...none, interests: ['3d-printing'] })).toBe('No communities match your search.');
  expect(gatheringEmptyText('event', { ...none, filter: 'interested' })).toBe('No events match your search.');
  expect(gatheringEmptyText('event', { ...none, filter: 'going' })).toBe('You haven’t joined any matching events yet.');
  expect(gatheringEmptyText('space', { ...none, filter: 'saved' })).toBe('You haven’t saved any matching communities yet.');
  expect(gatheringEmptyText('event', { ...none, nothingText: 'No events yet on this profile.' })).toBe('No events yet on this profile.');
  expect(gatheringEmptyText('event', { ...none, search: 'x', nothingText: 'No events yet on this profile.' })).toBe('No events match your search.');
});

// Open-directory listings credit every source with its licence; operator facts need no line.
test('community listing attribution names OpenStreetMap and the licences', () => {
  expect(listingAttribution({ name: 'xHain', url: 'https://x-hain.de/' })).toBe('');
  expect(listingAttribution({
    name: 'OpenStreetMap', url: 'https://www.openstreetmap.org/node/1', licence: 'ODbL-1.0',
    sources: [
      { name: 'OpenStreetMap', url: 'https://www.openstreetmap.org/node/1', licence: 'ODbL-1.0' },
      { name: 'Wikidata', url: 'https://www.wikidata.org/wiki/Q1', licence: 'CC0-1.0' },
      { name: 'Example Space', url: 'https://example.org/', licence: 'operator-published facts' },
    ],
  })).toBe('Data: © OpenStreetMap contributors (ODbL), Wikidata (CC0)');
  expect(listingAttribution({ name: 'Wikidata', url: 'https://www.wikidata.org/wiki/Q2', licence: 'CC0-1.0' }))
    .toBe('Data: Wikidata (CC0)');
});
