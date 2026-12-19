import { readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';

// Design rule (AGENTS.md "Design rules"): every section heading of the profile and the contact
// form is the shared SectionHeader, which requires an icon. A raw <h2>/<h3> there is a one-off.
const SCREENS = ['ProfileCards.tsx', 'ContactForm.tsx', 'PrivateMessengers.tsx'];

for (const file of SCREENS) {
  test(`${file}: section headings use SectionHeader with an icon`, () => {
    const source = readFileSync(new URL(`../../src/lib/components/${file}`, import.meta.url), 'utf8');
    expect(source.match(/<h[2-6][\s>]/g) ?? [], 'raw heading tags').toEqual([]);
    for (const tag of source.match(/<(?:SectionHeader|RowTitle)\b[^>]*>/g) ?? []) expect(tag, 'heading without icon').toMatch(/glyph=/);
  });
}
