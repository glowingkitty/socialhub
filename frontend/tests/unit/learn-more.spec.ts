import { existsSync, readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';
import { TOPICS, sourceUrl } from '../../src/lib/learn-more';
import topicsFile from '../../src/lib/learn-more-topics.json' with { type: 'json' };
import reviewed from '../../src/lib/learn-more-reviewed.json' with { type: 'json' };
import { dependencyHashes } from '../../scripts/learn-more-deps.mjs';

// Learn more (docs/specs/learn-more.md): every section and privacy sheet has English and German
// text, code links open the current file on main and the files exist, the page stays short, and
// each sheet's texts were reviewed against the current state of the code they depend on.
const catalog = (lang: string, ns: string) => JSON.parse(readFileSync(new URL(`../../src/lib/i18n/messages/${lang}/${ns}.json`, import.meta.url), 'utf8')) as Record<string, string>;
const repo = new URL('../../../', import.meta.url);
const KIND_LABEL = { code: 'seeCode', app: 'seeApp', table: 'seeTable', doc: 'seeDoc', test: 'seeTest', setup: 'seeSetup' } as const;
const cap = (id: string) => id[0].toUpperCase() + id.slice(1);

test('every section and privacy sheet has English and German text', () => {
  expect(TOPICS.map((topic) => topic.id)).toEqual(['connect', 'remember', 'chats', 'posts', 'events', 'spaces', 'projects']);
  for (const lang of ['en', 'de']) {
    const page = catalog(lang, 'learnMore'), sheet = catalog(lang, 'featurePrivacy');
    for (const topic of TOPICS) {
      for (const part of ['Title', 'Body']) expect(page[`${topic.id}${part}`], `${lang} ${topic.id}${part}`).toBeTruthy();
      for (const part of ['Process', 'Who', 'More', 'Limit']) expect(sheet[`${topic.id}${part}`], `${lang} ${topic.id}${part}`).toBeTruthy();
      for (const type of topic.dataTypes) for (const part of ['Title', 'Who', 'Where', 'Server']) expect(sheet[`data${cap(type)}${part}`], `${lang} data${cap(type)}${part}`).toBeTruthy();
      for (const source of topic.sources) {
        expect(sheet[KIND_LABEL[source.kind]]).toContain('{topic}');
        expect(sheet[`topic${source.topic}`], `${lang} topic${source.topic}`).toBeTruthy();
      }
    }
  }
});

test('the page outside the sheets stays under 120 words', () => {
  for (const lang of ['en', 'de']) {
    const page = catalog(lang, 'learnMore');
    const shown = ['eyebrow', 'heroTitle', 'heroLead', 'openApp', 'finalTitle', 'finalBody', 'openApp', 'back',
      ...TOPICS.flatMap((topic) => [`${topic.id}Title`, `${topic.id}Body`, 'privacy'])];
    const words = shown.map((key) => page[key]).join(' ').split(/\s+/).filter(Boolean).length;
    expect(words, `${lang}: ${words} words`).toBeLessThan(lang === 'en' ? 120 : 130);
  }
});

test('code links open the current file on main, without line numbers, and the files exist', () => {
  for (const topic of TOPICS) for (const path of [...topic.sources.map((source) => source.path), ...topic.depends]) {
    expect(existsSync(new URL(path, repo)), `linked file is gone: ${path}`).toBe(true);
    const url = sourceUrl({ path });
    expect(url).toMatch(/^https:\/\/github\.com\/glowingkitty\/socialhub\/(blob|tree)\/main\/[^#]+$/);
  }
  for (const lang of ['en', 'de']) for (const text of Object.values(catalog(lang, 'featurePrivacy')))
    expect(text).not.toMatch(/\b[0-9a-f]{9,40}\b|\blines?\s+\d|Zeilen?\s+\d|\.rs\b|\.tsx?\b|\.sql\b/);
});

test('each privacy sheet was reviewed in English and German against what it depends on now', () => {
  const state = reviewed as Record<string, { langs: string[]; deps: Record<string, string> }>;
  for (const topic of topicsFile.topics) {
    const fix = `check the EN and DE "${topic.id}" privacy texts against it, then run node frontend/scripts/learn-more-review.mjs ${topic.id}`;
    expect(state[topic.id]?.langs?.sort(), `${topic.id}: not reviewed in both languages; ${fix}`).toEqual(['de', 'en']);
    const now = dependencyHashes(topic) as Record<string, string>;
    for (const [dep, hash] of Object.entries(now)) expect(state[topic.id].deps[dep], `${dep} changed since the last review: ${fix}`).toBe(hash);
    expect(Object.keys(state[topic.id].deps).sort(), `${topic.id}: dependencies changed; ${fix}`).toEqual(Object.keys(now).sort());
  }
});

test('the page never claims an outside audit, open source or that the server sees nothing', () => {
  for (const lang of ['en', 'de']) {
    const text = [...Object.values(catalog(lang, 'learnMore')), ...Object.values(catalog(lang, 'featurePrivacy'))].join('\n');
    expect(text).not.toMatch(/server (can’t|cannot) see anything|sieht nichts|audited by|unabhängig geprüft|open source|lockdown/i);
  }
});
