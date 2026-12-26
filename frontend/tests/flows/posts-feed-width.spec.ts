import { expect, test } from '../motion';
import { settled } from '../settle';
import { profileView, viewControl } from '../post-views';
import { inNewLook } from '../refined';

for (const profile of [false, true]) {
  test(`${profile ? 'profile Posts' : 'Posts'} eases the centered width both ways`, { tag: '@motion' }, async ({ page }) => {
    await page.setViewportSize({ width: 1920, height: 1080 });
    await page.goto(profile ? '/?panel=profile:lena#people' : '/#posts');
    const feed = page.getByRole('region', { name: profile ? 'Profile posts' : 'Posts by city' });
    const scope = profile ? page.getByRole('group', { name: 'Profile post views' }) : page.locator('.app-shell');
    const toggle = profile ? await inNewLook(page) ? scope.getByRole('button', { name: 'Search and filter' }) : viewControl(scope, 'grid') : viewControl(page, 'grid');
    if (profile && await inNewLook(page)) {
      // An opened refined profile has one column of 640px; list and grid share it, so nothing moves.
      await expect(feed).toHaveCSS('width', '640px');
      await settled(page);
      const before = await toggle.boundingBox();
      await profileView(scope, 'Show list');
      await expect(feed).toHaveCSS('width', '640px');
      // Pressed buttons shrink a little for a moment.
      await expect.poll(() => toggle.boundingBox()).toEqual(before);
      return;
    }
    const from = profile ? 1280 : 720;
    const to = profile ? 720 : 1280;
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
      }, profile ? '.profile-view-controls .grid-fab' : '.app-shell > .grid-fab, .app-shell > .view-pill > .grid-fab');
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
}
