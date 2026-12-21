import { expect, test } from '../motion';
import { settled } from '../settle';

test('Posts eases the centered width both ways', { tag: '@motion' }, async ({ page }) => {
  await page.setViewportSize({ width: 1920, height: 1080 });
  await page.goto('/#posts');
  const feed = page.getByRole('region', { name: 'Posts by city' });
  const scope = page.locator('.app-shell');
  const toggle = scope.locator('> .grid-fab');
  const from = 720;
  const to = 1280;
  await expect(feed).toHaveCSS('width', `${from}px`);
  await settled(page);
  const controlPosition = await toggle.boundingBox();

  for (const [before, after] of [[from, to], [to, from]]) {
    const samples = await feed.evaluate(async (node, selector) => {
      const toggle = document.querySelector<HTMLButtonElement>(selector)!;
      const outer = node.parentElement!.getBoundingClientRect();
      const started = new Promise<CSSTransition>((resolve, reject) => {
        const deadline = window.setTimeout(() => reject(new Error('The feed did not transition max-width')), 2000);
        const onStart = (event: Event) => {
          if (!(event instanceof TransitionEvent) || event.target !== node || event.propertyName !== 'max-width') return;
          node.removeEventListener('transitionrun', onStart);
          window.clearTimeout(deadline);
          const transition = node.getAnimations().find((animation): animation is CSSTransition =>
            animation instanceof CSSTransition && animation.transitionProperty === 'max-width');
          if (transition) resolve(transition);
          else reject(new Error('The feed width transition was not available'));
        };
        node.addEventListener('transitionrun', onStart);
      });
      toggle.click();
      const transition = await started;
      const duration = Number(transition.effect!.getTiming().duration);
      transition.pause();
      const frames = [0, 0.2, 0.4, 0.6, 0.8, 1].map(progress => {
        transition.currentTime = duration * progress;
        const frame = node.getBoundingClientRect();
        return { width: frame.width, centerOffset: frame.left + frame.width / 2 - (outer.left + outer.width / 2) };
      });
      transition.finish();
      return { frames, duration };
    }, '.app-shell > .grid-fab');
    expect(samples.duration).toBe(220);
    const [low, high] = [Math.min(before, after), Math.max(before, after)];
    expect(samples.frames[0].width).toBeCloseTo(before, 0);
    expect(samples.frames[5].width).toBeCloseTo(after, 0);
    expect(samples.frames.slice(1, -1).every(({ width }) => width > low && width < high)).toBe(true);
    expect(Math.max(...samples.frames.map(({ centerOffset }) => Math.abs(centerOffset)))).toBeLessThan(1);
    const direction = Math.sign(after - before);
    expect(samples.frames.every(({ width }, index) => index === 0 || (width - samples.frames[index - 1].width) * direction > 0)).toBe(true);
    await expect(feed).toHaveCSS('width', `${after}px`);
    expect(await toggle.boundingBox()).toEqual(controlPosition);
  }
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await expect(feed).toHaveCSS('transition-property', 'none');
});
