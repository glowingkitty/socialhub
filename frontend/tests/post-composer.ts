import { expect, type Locator, type Page } from '@playwright/test';

export async function openPostAttachmentChooser(composer: Locator) {
  await composer.getByRole('button', { name: 'Add', exact: true }).click();
  await composer.getByRole('button', { name: 'Add attachment', exact: true }).click();
}

/**
 * The floating + stays out of the way while the expanded Posts composer is on screen; once the
 * draft is scrolled away, + moves the same draft into the Create post sheet. This scrolls the
 * inline composer out of view so the + can be used.
 */
export async function scrollPostComposerAway(page: Page, composer: Locator) {
  await page.locator('#main-content').evaluate((main) => {
    let scroller: Element | null = main.querySelector('.posts-composer-slot');
    while (scroller && !(scroller.scrollHeight > scroller.clientHeight && /auto|scroll/.test(getComputedStyle(scroller).overflowY))) scroller = scroller.parentElement;
    (scroller ?? document.scrollingElement!).scrollBy(0, 4000);
  });
  await expect(composer).not.toBeInViewport();
}
