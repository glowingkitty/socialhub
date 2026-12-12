import { posts, people } from '#lib/fixtures';
import type { Person, Post } from '#lib/types';

const pick = (id: string) => structuredClone(posts.find((post) => post.id === id)!) as Post;
const author = (id: string) => structuredClone(people.find((person) => person.id === id)!) as Person;
const studio = pick('studio-motion');
const craft = pick('craft-night');
const long = { ...pick('woodwork-question'), text: `${pick('woodwork-question').text}\n\nI tried a test patch with linseed oil last week, but it darkened the wood more than I expected. Any tips for keeping it light?` };
const noop = () => {};

export default {
  item: { kind: 'post', id: craft.id, audience: craft.audience, author: 'Marco' },
  onOpen: noop,
  state: { state: 'available', post: craft, author: author('marco') },
};
export const variants = {
  aiImage: { item: { kind: 'post', id: studio.id, audience: 'public' }, onOpen: noop, state: { state: 'available', post: studio, author: author('lena') } },
  longText: { item: { kind: 'post', id: long.id, audience: long.audience }, onOpen: noop, state: { state: 'available', post: long, author: author('ellie') } },
  snapshot: { item: { kind: 'post', id: 'remote', audience: 'public', author: 'Ana Lima', createdAt: '2026-12-12T08:30:00Z',
    text: 'Sunset swim at the lake. The water was colder than it looked.', location: 'Lisbon', mediaCount: 3, mediaKind: 'video' },
    onOpen: noop, state: { state: 'offline' } },
  unavailable: { item: { kind: 'post', id: 'x', audience: 'close', author: 'Ana' }, onOpen: noop, state: { state: 'unavailable' } },
  deleted: { item: { kind: 'post', id: 'y', audience: 'public', author: 'Ana' }, onOpen: noop, state: { state: 'deleted' } },
};
