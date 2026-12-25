import { inNewLook } from '../refined';
import { test, expect, type Page } from '../motion';
import { events, listen, preview } from '../helpers';

// Chat composer: Send only appears with something to send (scale + fade, the field
// resizes smoothly), and the emoji button opens an emoji/sticker panel in the keyboard's place.

const field = (page: Page) => page.getByRole('textbox', { name: 'Message', exact: true });
const send = (page: Page) => page.getByRole('button', { name: 'Send', exact: true });

async function sampleWidth(page: Page, selector: string, action: () => Promise<unknown>) {
  await page.evaluate((selector) => {
    (window as unknown as { __widths: Promise<number[]> }).__widths = new Promise((resolve) => {
      const values: number[] = [];
      const start = performance.now();
      const frame = () => {
        values.push(document.querySelector(selector)!.getBoundingClientRect().width);
        if (performance.now() - start < 450) requestAnimationFrame(frame);
        else resolve(values);
      };
      requestAnimationFrame(frame);
    });
  }, selector);
  await action();
  return page.evaluate(() => (window as unknown as { __widths: Promise<number[]> }).__widths);
}

// Record the send button's script animations as they start (they finish in 200 ms).
async function recordAnimations(page: Page) {
  await page.evaluate(() => {
    const calls: { easing: string; duration: number; frames: [string, string][] }[] = [];
    (window as unknown as { __sendAnimations: typeof calls }).__sendAnimations = calls;
    const original = Element.prototype.animate;
    Element.prototype.animate = function (this: Element, keyframes, options) {
      const animation = original.call(this, keyframes, options);
      if (this.classList.contains('send')) {
        const timing = (animation.effect as KeyframeEffect).getTiming();
        calls.push({ easing: String(timing.easing), duration: Number(timing.duration), frames: (animation.effect as KeyframeEffect).getKeyframes().map((frame) => [String(frame.transform), String(frame.opacity)]) });
      }
      return animation;
    };
  });
}
const recorded = (page: Page) => page.evaluate(() => (window as unknown as { __sendAnimations: { easing: string; duration: number; frames: [string, string][] }[] }).__sendAnimations);

test('send appears only with something to send, with a springy scale + fade and a smooth resize', { tag: '@motion' }, async ({ page }) => {
  await preview(page, 'MessageComposer');
  await listen(page, 'preview-send-message', 'window');
  // Empty: no Send button (the field takes its place).
  await expect(send(page)).toHaveCount(0);
  const wide = (await page.locator('.input-wrap').boundingBox())!.width;
  await field(page).fill('   ');
  await expect(send(page)).toHaveCount(0);
  await field(page).fill('');
  // Typing: Send scales and fades in; the field narrows through in-between widths.
  await recordAnimations(page);
  const widths = await sampleWidth(page, '.input-wrap', () => field(page).pressSequentially('Hi'));
  await expect(send(page)).toBeVisible();
  const entrance = await recorded(page);
  expect(entrance[0]).toMatchObject({ easing: 'cubic-bezier(0.34, 1.4, 0.64, 1)', duration: 200 });
  expect(entrance[0].frames).toEqual([['scale(0.4)', '0'], ['scale(1)', '1']]);
  const narrow = (await page.locator('.input-wrap').boundingBox())!.width;
  expect(narrow).toBeLessThan(wide - 40);
  expect(widths.some((width) => width < wide - 2 && width > narrow + 2), 'the field resizes smoothly').toBe(true);
  // Shift+Enter is a new line, Enter sends; then Send leaves again with a fade.
  await field(page).press('Shift+Enter');
  await field(page).pressSequentially('there');
  await field(page).press('Enter');
  await expect.poll(() => events(page)).toEqual(['Hi\nthere']);
  await expect(field(page)).toHaveValue('');
  await expect(send(page)).toHaveCount(0);
  const exit = (await recorded(page)).at(-1)!;
  expect(exit.frames).toEqual([['scale(1)', '1'], ['scale(0.4)', '0']]);
  await expect.poll(() => page.locator('.send').evaluate((element) => getComputedStyle(element).opacity)).toBe('0');
  // An attachment alone counts as something to send.
  await page.getByLabel('Choose a local attachment', { exact: true }).setInputFiles({ name: 'note.txt', mimeType: 'text/plain', buffer: Buffer.from('x') });
  await expect(send(page)).toBeVisible();
  await page.getByRole('button', { name: 'Remove attachment' }).click();
  await expect(send(page)).toHaveCount(0);
});

test('emoji panel: opens in the keyboard area, inserts at the caret, searches, remembers recent ones', { tag: '@motion' }, async ({ page }) => {
  await preview(page, 'MessageComposer');
  await field(page).fill('Hello world');
  await field(page).evaluate((element: HTMLTextAreaElement) => element.setSelectionRange(5, 5));
  const toggle = page.getByRole('button', { name: 'Show emoji and stickers' });
  await expect(toggle).toHaveAttribute('aria-expanded', 'false');
  const heights = await page.evaluate(() => {
    (window as unknown as { __heights: Promise<number[]> }).__heights = new Promise((resolve) => {
      const values: number[] = [];
      const start = performance.now();
      const frame = () => {
        values.push(document.querySelector('.panel-reveal')?.getBoundingClientRect().height ?? 0);
        if (performance.now() - start < 500) requestAnimationFrame(frame);
        else resolve(values);
      };
      requestAnimationFrame(frame);
    });
  });
  void heights;
  await toggle.click();
  const panel = page.getByRole('region', { name: 'Emoji and stickers' });
  await expect(panel).toBeVisible();
  const grown = await page.evaluate(() => (window as unknown as { __heights: Promise<number[]> }).__heights);
  const full = grown.at(-1)!;
  expect(full).toBeGreaterThan(240);
  expect(grown.some((height) => height > 2 && height < full - 2), 'the panel slides open').toBe(true);
  // The toggle now returns to the keyboard.
  const keyboard = page.getByRole('button', { name: 'Show keyboard' });
  await expect(keyboard).toHaveAttribute('aria-expanded', 'true');
  // Tapping an emoji inserts it at the caret; with a mouse the field keeps focus.
  await panel.getByRole('button', { name: 'red heart', exact: true }).click();
  await expect(field(page)).toHaveValue('Hello❤️ world');
  await expect(field(page)).toBeFocused();
  expect(await field(page).evaluate((element: HTMLTextAreaElement) => element.selectionStart)).toBe(5 + '❤️'.length);
  await panel.getByRole('button', { name: 'grinning face', exact: true }).click();
  await expect(field(page)).toHaveValue('Hello❤️😀 world');
  // Categories jump within the panel.
  await panel.getByRole('button', { name: 'Food & drink' }).click();
  await expect(panel.getByRole('button', { name: 'Food & drink' })).toHaveAttribute('aria-pressed', 'true');
  await expect(panel.getByRole('button', { name: 'pizza', exact: true })).toBeInViewport();
  // Search (behind its own button in the refined design).
  if (await inNewLook(page)) await panel.getByRole('button', { name: 'Search emoji' }).click();
  await panel.getByRole('searchbox', { name: 'Search emoji' }).fill('coffee');
  await expect(panel.getByRole('region', { name: 'Emoji search results' }).getByRole('button', { name: 'hot beverage' })).toBeVisible();
  await panel.getByRole('searchbox', { name: 'Search emoji' }).fill('zzzq');
  await expect(panel.getByRole('status')).toHaveText('No emoji found for “zzzq”');
  await panel.getByRole('searchbox', { name: 'Search emoji' }).fill('');
  // Escape closes the panel and returns to the field.
  await page.keyboard.press('Escape');
  await expect(panel).toBeHidden();
  await expect(field(page)).toBeFocused();
  await expect(page.getByRole('button', { name: 'Show emoji and stickers' })).toHaveAttribute('aria-expanded', 'false');
  // Recently used comes first on the next opening (newest first).
  await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
  const recent = panel.getByRole('region', { name: 'Recently used' });
  await expect(recent.getByRole('button').first()).toHaveAccessibleName('grinning face');
  await expect(recent.getByRole('button').nth(1)).toHaveAccessibleName('red heart');
  // The keyboard button closes it again.
  await page.getByRole('button', { name: 'Show keyboard' }).click();
  await expect(panel).toBeHidden();
});

test('arrow keys move between emoji', async ({ page }) => {
  await preview(page, 'MessageComposer');
  await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
  const panel = page.getByRole('region', { name: 'Emoji and stickers' });
  const first = panel.getByRole('button', { name: 'grinning face', exact: true });
  await first.focus();
  await page.keyboard.press('ArrowRight');
  await expect(panel.getByRole('button', { name: 'grinning face with big eyes', exact: true })).toBeFocused();
  await page.keyboard.press('ArrowDown');
  const focused = await page.evaluate(() => document.activeElement?.getAttribute('aria-label'));
  expect(focused).not.toBe('grinning face with big eyes');
  await page.keyboard.press('Enter');
  await expect(field(page)).not.toHaveValue('');
});

test('stickers: tapping one sends it as a sticker message', async ({ page }) => {
  await preview(page, 'MessageComposer');
  await listen(page, 'preview-send-sticker', 'window');
  await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
  const panel = page.getByRole('region', { name: 'Emoji and stickers' });
  await panel.getByRole('tab', { name: 'Stickers' }).click();
  await expect(panel.getByRole('tab', { name: 'Stickers' })).toHaveAttribute('aria-selected', 'true');
  await panel.getByRole('button', { name: 'Garden friends' }).click();
  await expect(panel.getByRole('heading', { name: 'Garden friends' })).toBeVisible();
  await panel.getByRole('button', { name: 'Send sticker: Busy bee' }).click();
  await expect.poll(() => events(page)).toEqual(['garden/bee']);
  // Every sticker image loads.
  for (const name of ['Hello & thanks', 'Garden friends', 'Maker night']) {
    await panel.getByRole('button', { name }).click();
    await expect.poll(() => panel.locator('.sticker-cell img').evaluateAll((images) => images.every((image) => (image as HTMLImageElement).complete && (image as HTMLImageElement).naturalWidth > 0))).toBe(true);
  }
});

test('in a chat: a sticker is sent as its own message and survives a reload', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /Open conversation with Christopher/ }).first().click();
  const conversation = page.getByRole('region', { name: 'Conversation with Christopher', exact: true });
  await expect(conversation).toBeVisible();
  await conversation.getByRole('button', { name: 'Show emoji and stickers' }).click();
  await conversation.getByRole('tab', { name: 'Stickers' }).click();
  await conversation.getByRole('button', { name: 'Send sticker: Hi!' }).click();
  const log = conversation.getByRole('log', { name: 'Messages' });
  await expect(log.getByRole('img', { name: 'Sticker: Hi!' }).last()).toBeVisible();
  // No bubble behind a sticker.
  expect(await log.locator('.bubble.sticker').last().evaluate((element) => getComputedStyle(element).backgroundColor)).toBe('rgba(0, 0, 0, 0)');
  await page.reload();
  await expect(page.getByRole('region', { name: 'Conversation with Christopher', exact: true }).getByRole('log', { name: 'Messages' }).getByRole('img', { name: 'Sticker: Hi!' }).last()).toBeVisible();
});

test.describe('reduced motion', () => {
  test.use({ reducedMotion: 'reduce' });
  test('send and the panel switch without animation', async ({ page }) => {
    await preview(page, 'MessageComposer');
    await field(page).fill('Hi');
    await expect(send(page)).toBeVisible();
    expect(await page.locator('.send').evaluate((element) => element.getAnimations().filter((animation) => !(animation instanceof CSSTransition)).length)).toBe(0);
    await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
    await expect(page.getByRole('region', { name: 'Emoji and stickers' })).toBeVisible();
    expect(await page.locator('.panel-reveal').evaluate((element) => getComputedStyle(element).transitionDuration)).toBe('0s');
  });
});

test('the message field grows with wrapped text instead of cutting it off', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /Christopher/ }).first().click();
  const input = field(page);
  const oneLine = (await input.boundingBox())!.height;
  await input.fill('See you at crafting night on Friday, I will bring the little lamp. '.repeat(2));
  await expect.poll(async () => (await input.boundingBox())!.height).toBeGreaterThan(oneLine + 10);
  // Nothing hidden inside the field until its maximum height; beyond that it scrolls.
  const fit = await input.evaluate((element) => ({ hidden: element.scrollHeight - element.clientHeight, height: element.getBoundingClientRect().height, max: parseFloat(getComputedStyle(element).maxHeight) }));
  if (fit.height < fit.max - 1) expect(fit.hidden).toBeLessThanOrEqual(1);
  else expect(fit.height).toBeCloseTo(fit.max, 0);
  await input.fill('');
  await expect.poll(async () => Math.round((await input.boundingBox())!.height)).toBe(Math.round(oneLine));
});
