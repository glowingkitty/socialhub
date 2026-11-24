import { expect, test } from '../motion';
import { settled } from '../settle';

for (const profile of [false, true]) {
  test(`${profile ? 'profile Posts' : 'Posts'} eases the centered width both ways`, { tag: '@motion' }, async ({ page }) => {
    await page.setViewportSize({ width: 1920, height: 1080 });
    await page.goto(profile ? '/?panel=profile:lena#people' : '/#posts');
    const feed = page.getByRole('region', { name: profile ? 'Profile posts' : 'Posts by city' });
    const scope = profile ? page.getByRole('group', { name: 'Profile post views' }) : page.locator('.app-shell');
    const toggle = scope.locator('> .grid-fab');
    const from = profile ? 1280 : 720;
    const to = profile ? 720 : 1280;
    await expect(feed).toHaveCSS('width', `${from}px`);
    await settled(page);
    const controlPosition = await toggle.boundingBox();

    for (const [before, after] of [[from, to], [to, from]]) {
      const samples = await feed.evaluate(async (node, selector) => {
        const toggle = document.querySelector<HTMLButtonElement>(selector)!;
        const widths: number[] = [];
        const centers: number[] = [];
        const outer = node.parentElement!.getBoundingClientRect();
        toggle.click();
        const start = performance.now();
        while (performance.now() - start < 320) {
          await new Promise(requestAnimationFrame);
          const frame = node.getBoundingClientRect();
          widths.push(frame.width);
          centers.push(frame.left + frame.width / 2 - (outer.left + outer.width / 2));
        }
        return { widths, centers };
      }, profile ? '.profile-view-controls > .grid-fab' : '.app-shell > .grid-fab');
      const [low, high] = [Math.min(before, after), Math.max(before, after)];
      expect(samples.widths.filter(width => width > low + 1 && width < high - 1).length).toBeGreaterThan(2);
      expect(Math.max(...samples.centers.map(Math.abs))).toBeLessThan(1);
      const direction = Math.sign(after - before);
      expect(samples.widths.every((width, index) => index === 0 || (width - samples.widths[index - 1]) * direction >= 0)).toBe(true);
      await expect(feed).toHaveCSS('width', `${after}px`);
      expect(await toggle.boundingBox()).toEqual(controlPosition);
    }
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await expect(feed).toHaveCSS('transition-property', 'none');
  });
}
