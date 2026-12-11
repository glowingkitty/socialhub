import { test, expect, type Page } from '../motion';
import { mockPlaces } from '../contact-helpers';
import { settled } from '../settle';

// Page transitions: 360 ms ease-in-out, transform/opacity only, no horizontal scrollbars.
const EASE = 'cubic-bezier(0.65, 0, 0.35, 1)';
const desktop = (page: Page) => page.viewportSize()!.width >= 900;
/** Drag like a finger: one move per frame, so release velocity is realistic. */
async function fingerDrag(page: Page, x: number, fromY: number, toY: number, steps: number) {
  await page.mouse.move(x, fromY);
  await page.mouse.down();
  for (let step = 1; step <= steps; step++) {
    await page.mouse.move(x, fromY + ((toY - fromY) * step) / steps);
    await page.waitForTimeout(16);
  }
}
type Sample = { t: number; x: number | null; y: number | null; opacity: number | null; overflow: number };

/**
 * Sample an element's translate and opacity on every frame for `ms` milliseconds, counted
 * from the frame the element first exists (so a slow click cannot cut a slide-in short).
 */
async function startSampling(page: Page, selector: string, ms = 900) {
  await page.evaluate(({ selector, ms }) => {
    const samples: unknown[] = [];
    const start = performance.now();
    let appeared: number | null = null;
    (window as unknown as { __motion: Promise<unknown[]> }).__motion = new Promise((resolve) => {
      const frame = () => {
        const element = document.querySelector(selector);
        if (element && appeared === null) appeared = performance.now();
        const style = element ? getComputedStyle(element) : null;
        const matrix = style && style.transform !== 'none' ? new DOMMatrixReadOnly(style.transform) : null;
        samples.push({
          t: performance.now() - start,
          x: element ? (matrix ? matrix.m41 : 0) : null,
          y: element ? (matrix ? matrix.m42 : 0) : null,
          opacity: style ? Number(style.opacity) : null,
          overflow: document.documentElement.scrollWidth - innerWidth,
        });
        const now = performance.now();
        if ((appeared === null || now - appeared < ms) && now - start < ms + 5000) requestAnimationFrame(frame);
        else resolve(samples);
      };
      requestAnimationFrame(frame);
    });
  }, { selector, ms });
}
/** Translate-x of the element once its animations have finished (the slide's end position). */
const settledX = (page: Page, selector: string) =>
  page.evaluate(async (selector) => {
    const element = document.querySelector(selector)!;
    await Promise.all(element.getAnimations().map((animation) => animation.finished.catch(() => undefined)));
    const transform = getComputedStyle(element).transform;
    return transform === 'none' ? 0 : new DOMMatrixReadOnly(transform).m41;
  }, selector);
const samples = (page: Page) => page.evaluate(() => (window as unknown as { __motion: Promise<Sample[]> }).__motion) as Promise<Sample[]>;
/** Timing of the first running animation on an element. */
const timing = (page: Page, selector: string) =>
  page.evaluate((selector) => {
    const animation = document.querySelector(selector)?.getAnimations()[0];
    const effect = animation?.effect as KeyframeEffect | undefined;
    return effect ? { duration: effect.getTiming().duration, easing: effect.getTiming().easing, keyframes: effect.getKeyframes().map((frame) => Object.keys(frame).filter((key) => !['offset', 'computedOffset', 'easing', 'composite'].includes(key))) } : null;
  }, selector);

test('opening a profile slides in from the right; back slides it out to the right', { tag: '@motion' }, async ({ page }) => {
  await page.goto('/#people');
  const card = page.locator('.people-grid [data-person-id]').first().getByRole('button');
  await expect(card).toBeVisible();
  await settled(page);
  await startSampling(page, '.context-pane');
  await card.click();
  expect(await timing(page, '.context-pane')).toEqual({ duration: 360, easing: EASE, keyframes: [['transform'], ['transform']] });
  const opening = (await samples(page)).filter((sample) => sample.x !== null);
  expect(opening.some((sample) => sample.x! > 40), 'starts off to the right').toBe(true);
  expect(await settledX(page, '.context-pane')).toBeCloseTo(0, 0);
  // Monotonic: never jumps back while sliding in.
  for (let index = 1; index < opening.length; index++) expect(opening[index].x!).toBeLessThanOrEqual(opening[index - 1].x! + 0.5);
  expect(Math.max(...opening.map((sample) => sample.overflow)), 'no horizontal scrollbar').toBeLessThanOrEqual(1);

  await startSampling(page, '[data-motion-clone]');
  await page.locator('.context-pane').getByRole('button', { name: /^Back to/ }).first().click();
  const closing = (await samples(page)).filter((sample) => sample.x !== null);
  expect(closing.some((sample) => sample.x! > 40), 'slides out to the right').toBe(true);
  for (let index = 1; index < closing.length; index++) expect(closing[index].x!).toBeGreaterThanOrEqual(closing[index - 1].x! - 0.5);
  await expect(page.locator('[data-motion-clone]')).toHaveCount(0);
  expect(Math.max(...closing.map((sample) => sample.overflow))).toBeLessThanOrEqual(1);
});

test('Add contact action → scan screen slides in from the right; camera starts only after it is in place', { tag: '@motion' }, async ({ page }) => {
  await page.addInitScript(() => {
    const record = (window as unknown as { __cameraAt?: number });
    const original = navigator.mediaDevices?.getUserMedia?.bind(navigator.mediaDevices);
    if (navigator.mediaDevices)
      navigator.mediaDevices.getUserMedia = (constraints) => {
        record.__cameraAt ??= performance.now();
        return original ? original(constraints) : Promise.reject(new Error('unsupported'));
      };
  });
  await page.goto('/#people');
  const fab = page.getByRole('button', { name: 'Add contact', exact: true });
  await expect(fab).toBeVisible();
  await fab.click();
  const action = page.getByRole('menuitem', { name: 'Add contact', exact: true });
  await expect(action).toBeVisible();
  const surface = desktop(page) ? '.contact-panel' : '.add-page';
  await startSampling(page, surface);
  await action.click();
  await page.evaluate((surface) => {
    const animation = document.querySelector(surface)!.getAnimations()[0];
    void animation.finished.then(() => ((window as unknown as { __slideDone: number }).__slideDone = performance.now()));
  }, surface);
  expect((await timing(page, surface))?.easing).toBe(EASE);
  const slide = (await samples(page)).filter((sample) => sample.x !== null);
  expect(slide.some((sample) => sample.x! > 100)).toBe(true);
  expect(await settledX(page, surface)).toBeCloseTo(0, 0);
  expect(Math.max(...slide.map((sample) => sample.overflow))).toBeLessThanOrEqual(1);
  // Choosing Add contact opens the scanner. The camera starts after the slide.
  await expect.poll(() => page.evaluate(() => (window as unknown as { __cameraAt?: number }).__cameraAt)).toBeTruthy();
  const { cameraAt, slideDone } = await page.evaluate(() => ({ cameraAt: (window as unknown as { __cameraAt: number }).__cameraAt, slideDone: (window as unknown as { __slideDone: number }).__slideDone }));
  expect(cameraAt, 'camera requested after the slide finished').toBeGreaterThanOrEqual(slideDone - 2);
  // Desktop: the plus button fades and scales out instead of disappearing.
  if (desktop(page)) {
    const button = page.locator('.add-fab');
    await expect(button).toHaveClass(/fab-hidden/);
    expect(await button.evaluate((element) => getComputedStyle(element).transitionProperty)).toContain('opacity');
    await expect.poll(() => button.evaluate((element) => getComputedStyle(element).opacity)).toBe('0');
    expect(await button.evaluate((element) => getComputedStyle(element).scale)).toBe('0.6');
    await page.getByRole('button', { name: 'Back to people' }).click();
    await expect(fab).toBeVisible();
    await expect.poll(() => button.evaluate((element) => getComputedStyle(element).opacity)).toBe('1');
  }
});

test('the sheet drives the scanner → form transition: a short drag springs back, a long one rises; Back reverses it', { tag: '@motion' }, async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#add_contact');
  const label = page.getByText(desktop(page) ? 'Click' : 'Swipe up', { exact: true });
  await expect(label).toBeVisible();
  await page.waitForTimeout(450);
  const box = (await label.boundingBox())!;
  const reveal = () => page.evaluate(() => Number(document.querySelector<HTMLElement>('.add-view')!.style.getPropertyValue('--reveal') || 0));
  // Short drag: progress follows the finger, then eases back to the scanner.
  await fingerDrag(page, box.x + box.width / 2, box.y + box.height / 2, box.y - 60, 12);
  await page.waitForTimeout(120);
  expect(await reveal()).toBeGreaterThan(0.05);
  expect(await reveal()).toBeLessThan(0.4);
  await page.mouse.up();
  await expect.poll(reveal).toBe(0);
  await expect(page.getByRole('region', { name: 'Enter a contact' })).toHaveCount(0);
  // Long drag: it continues from where it was released and settles in the form, easing smoothly.
  await fingerDrag(page, box.x + box.width / 2, box.y + box.height / 2, box.y - 360, 12);
  const released = await reveal();
  await startSampling(page, '.form-layer', 600);
  await page.mouse.up();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await expect(form).toBeVisible();
  const rising = (await samples(page)).filter((sample) => sample.opacity !== null).map((sample) => sample.opacity!);
  // From the release on it only rises (a last pointer move may land on the first frame).
  const low = rising.indexOf(Math.min(...rising));
  expect(rising[low]).toBeGreaterThanOrEqual(released - 0.1);
  for (let index = low + 1; index < rising.length; index++) expect(rising[index]).toBeGreaterThanOrEqual(rising[index - 1] - 0.01);
  // Back reverses it continuously to the scanner; the draft is kept.
  await startSampling(page, '.form-layer', 700);
  await page.getByRole('button', { name: 'Back to scanner' }).click();
  const leaving = (await samples(page)).filter((sample) => sample.opacity !== null).map((sample) => sample.opacity!);
  expect(leaving.some((value) => value > 0.05 && value < 0.95), 'passes through intermediate opacity').toBe(true);
  for (let index = 1; index < leaving.length; index++) expect(leaving[index]).toBeLessThanOrEqual(leaving[index - 1] + 0.01);
  await expect(page.getByRole('button', { name: 'Back to editing contact' })).toBeVisible();
  // Tap/click runs the same transition.
  await page.getByRole('button', { name: 'Back to editing contact' }).click();
  await expect(form).toBeVisible();
});

test('save crossfades into the saved profile instead of sliding', { tag: '@motion' }, async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByLabel('Name', { exact: true }).fill('Robin Lee');
  await page.waitForTimeout(450);
  await startSampling(page, '.context-pane', 800);
  await form.getByRole('button', { name: 'Save contact' }).click();
  await expect(page.getByRole('region', { name: 'Contact details' }).getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  const fade = (await samples(page)).filter((sample) => sample.opacity !== null);
  expect(fade.some((sample) => sample.opacity! > 0.05 && sample.opacity! < 0.95), 'opacity crossfades').toBe(true);
  expect(fade.every((sample) => Math.abs(sample.x!) < 0.5), 'no slide').toBe(true);
  await expect.poll(() => page.locator('.context-pane').evaluate((element) => Number(getComputedStyle(element).opacity))).toBe(1);
});

test.describe('reduced motion', () => {
  test.use({ reducedMotion: 'reduce' });
  test('profile, add contact and sheet use simple fades', async ({ page }) => {
    // The 200 ms fades can finish within one CI round-trip; slow page animations 10x (Chromium
    // DevTools protocol) so the polls below see them. Durations and keyframes are unchanged.
    const devtools = await page.context().newCDPSession(page);
    await devtools.send('Animation.enable');
    await page.goto('/#people');
    await devtools.send('Animation.setPlaybackRate', { playbackRate: 0.1 });
    await page.locator('.people-grid [data-person-id]').first().getByRole('button').click();
    await expect.poll(() => timing(page, '.context-pane')).toMatchObject({ keyframes: [['opacity'], ['opacity']] });
    await page.locator('.context-pane').getByRole('button', { name: /^Back to/ }).first().click();
    await expect(page.locator('.context-pane')).toHaveCount(0);
    await page.getByRole('button', { name: 'Add contact', exact: true }).click();
    await page.getByRole('menuitem', { name: 'Add contact', exact: true }).click();
    const surface = desktop(page) ? '.contact-panel' : '.add-page';
    await expect(page.locator(surface)).toBeVisible();
    const transforms = await page.evaluate(() =>
      document.getAnimations().flatMap((animation) => (animation.effect as KeyframeEffect).getKeyframes().filter((frame) => 'transform' in frame)).length,
    );
    expect(transforms, 'no sliding under reduced motion').toBe(0);
    await page.getByRole('button', { name: 'Add a contact manually' }).click();
    await expect(page.getByRole('region', { name: 'Enter a contact' })).toBeVisible();
    // Scanner → form under reduced motion: only the fade (no transform on the rising form).
    expect(await page.locator('.form-layer').evaluate((element) => getComputedStyle(element).transform)).toBe('none');
  });
});
