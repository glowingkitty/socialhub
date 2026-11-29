import { expect, test } from '@playwright/test';
import { hiddenAiText, withoutAiMedia } from '../../src/lib/ai-filter-rules';
import type { Post } from '../../src/lib/types';

const post = (id: string, extra: Partial<Post> = {}): Post => ({ id, authorId: 'a', text: id, time: '', audience: 'public', liked: false, likes: 0, comments: [], ...extra });

test('only posts with the AI label are hidden; unchecked (e.g. encrypted) posts never are', () => {
  const posts = [post('ai', { ai: true }), post('mixed', { aiMedia: [1] }), post('real', { aiMedia: [] }), post('met', { audience: 'met' })];
  expect(withoutAiMedia(posts, false)).toEqual({ kept: posts, hidden: 0 });
  const { kept, hidden } = withoutAiMedia(posts, true);
  expect(kept.map((p) => p.id)).toEqual(['real', 'met']);
  expect(hidden).toBe(2);
  expect(hiddenAiText(1)).toBe('1 post with AI media hidden');
  expect(hiddenAiText(3)).toBe('3 posts with AI media hidden');
});
