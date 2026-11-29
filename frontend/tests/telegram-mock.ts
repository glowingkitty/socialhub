import type { Page, Route } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';

/**
 * A mocked Telegram import for the demo build (docs/specs/stickers.md "Tests"): answers the demo
 * store's `/__demo/telegram/…` requests in the shape of the server's Bot API helper, with the
 * synthetic fixtures from scripts/stickers/make-fixtures.sh. Never real third-party stickers.
 *
 * Packs: `fixture_pack` (static WebP, animated TGS, VP9 video, plus one file Telegram refuses),
 * `big_pack` (30 static stickers). Anything else is `sticker_pack_not_found`; the name
 * `busy_pack` answers `telegram_rate_limited`.
 */
const dir = fileURLToPath(new URL('./fixtures/stickers/', import.meta.url));
const file = (name: string) => readFile(dir + name);

const item = (id: string, format: string, emoji: string, thumb?: string) => ({
  file_id: id,
  ticket: `t-${id}`,
  format,
  emoji,
  width: 512,
  height: 512,
  ...(thumb ? { thumbnail: { file_id: thumb, ticket: `t-${thumb}` } } : {}),
});
const FILES: Record<string, string> = {
  STATIC_FILE_01: 'static.webp',
  STATIC_THUMB_01: 'static-thumb.webp',
  ANIMATED_FILE_1: 'animated.tgs',
  ANIMATED_THUMB1: 'animated-thumb.webp',
  VIDEO_FILE_0001: 'video.webm',
  VIDEO_THUMB_001: 'video-thumb.webp',
};

export interface TelegramMock {
  /** Requests answered, by path (lookups and files). */
  requests: string[];
}

export async function mockTelegram(page: Page): Promise<TelegramMock> {
  const mock: TelegramMock = { requests: [] };
  const json = (route: Route, status: number, body: unknown) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(body) });
  await page.route('**/__demo/telegram/**', async (route) => {
    const url = new URL(route.request().url());
    mock.requests.push(url.pathname);
    const set = /\/sets\/([^/]+)$/.exec(url.pathname);
    if (set) {
      const name = decodeURIComponent(set[1]);
      if (name === 'busy_pack') return json(route, 429, { detail: 'telegram_rate_limited' });
      if (name === 'fixture_pack')
        return json(route, 200, {
          name, title: 'Fixture pack', sticker_type: 'regular', link: `https://t.me/addstickers/${name}`, total: 4, truncated: false,
          stickers: [
            item('STATIC_FILE_01', 'webp', '😀', 'STATIC_THUMB_01'),
            item('ANIMATED_FILE_1', 'tgs', '🎉', 'ANIMATED_THUMB1'),
            item('VIDEO_FILE_0001', 'webm', '🐝', 'VIDEO_THUMB_001'),
            item('EVIL_FILE_00001', 'webp', '😈'),
          ],
        });
      if (name === 'big_pack')
        return json(route, 200, {
          name, title: 'Big pack', sticker_type: 'regular', link: `https://t.me/addstickers/${name}`, total: 30, truncated: false,
          stickers: Array.from({ length: 30 }, () => item('STATIC_FILE_01', 'webp', '⭐')),
        });
      return json(route, 404, { detail: 'sticker_pack_not_found' });
    }
    const id = decodeURIComponent(url.pathname.split('/').pop() ?? '');
    const name = FILES[id];
    if (!name || url.searchParams.get('ticket') !== `t-${id}`) return json(route, 422, { detail: 'not_a_sticker_file' });
    return route.fulfill({ status: 200, contentType: 'application/octet-stream', body: await file(name) });
  });
  return mock;
}
