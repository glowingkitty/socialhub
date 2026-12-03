import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

// Marco, 30 Nov 2026: a guest's locked attach button explains itself in a tooltip that goes away
// after about 3 seconds (and shows while a mouse hovers); no stray second circle on the button.
const hint = (page: import('@playwright/test').Page) => page.locator('.attach-hint.shown');

test('the locked attach hint is a tooltip: 3 s after a tap, and on mouse hover', async ({ page }) => {
  await preview(page, 'MessageComposer', 'locked');
  const attach = page.getByRole('button', { name: /^Attach a/ });
  await expect(attach).toHaveAttribute('aria-disabled', 'true');
  // No native title tooltip on top of ours.
  await expect(attach).not.toHaveAttribute('title', /.*/);
  await attach.click({ force: true }); // aria-disabled stays tappable to explain why
  await expect(hint(page)).toHaveText('Create a free account to send photos and files');
  await expect(hint(page)).toHaveCount(0, { timeout: 4_500 });
  // Tapping the microphone explains the same.
  await page.getByRole('button', { name: 'Record a voice message' }).click({ force: true });
  await expect(hint(page)).toBeVisible();
  await expect(hint(page)).toHaveCount(0, { timeout: 4_500 });
  // Mouse: shown while hovering, gone when the pointer leaves.
  await attach.hover({ force: true });
  await expect(hint(page)).toBeVisible();
  await page.mouse.move(0, 0);
  await expect(hint(page)).toHaveCount(0);
  // Screen readers still get the reason.
  await expect(page.locator('#composer-attach-hint')).toHaveText('Create a free account to send photos and files');
});

// The second circle: the whole button faded to 45 % let its drop shadow show through the
// see-through background. Now the background stays solid and only the icon dims.
for (const variant of ['locked', 'disabled'])
  test(`the ${variant} attach button keeps a solid background (no shadow showing through)`, async ({ page }) => {
    await preview(page, 'MessageComposer', variant);
    const attach = page.getByRole('button', { name: /^Attach a/ });
    const look = await attach.evaluate((el) => {
      let opacity = 1;
      for (let node: Element | null = el; node; node = node.parentElement) opacity *= Number(getComputedStyle(node).opacity);
      const bg = getComputedStyle(el).backgroundColor;
      return { opacity, bg, icon: Number(getComputedStyle(el.querySelector('.icon')!).opacity), before: getComputedStyle(el, '::before').content, after: getComputedStyle(el, '::after').content };
    });
    expect(look.opacity).toBe(1);
    expect(look.bg).not.toMatch(/rgba\(.*, 0(\.\d+)?\)$/);
    expect(look.icon).toBeLessThan(1);
    expect(look.before).toBe('none');
    expect(look.after).toBe('none');
  });
