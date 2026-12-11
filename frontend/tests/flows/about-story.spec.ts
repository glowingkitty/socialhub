import { openPostAttachmentChooser } from '../post-composer';
import { expect, test, type Page } from '@playwright/test';

// The About me story on your own profile in the browser-local demo (owner request, 5 Dec 2026;
// lib/about-story.ts): add prompt cards, a linked project and a highlighted photo; reorder by
// dragging the handle and with the keyboard (Move up/down, ↑/↓ on the handle); edit and delete;
// everything is kept across a reload; the project card opens the project and the photo its post.
// Real accounts, encryption and who sees what: tests/real/about-story.spec.ts. Native:
// AboutStoryUITests.

async function photo(page: Page) {
  const bytes = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 120, height: 120 });
    const context = canvas.getContext('2d')!;
    context.fillStyle = '#2f6f68';
    context.fillRect(0, 0, 120, 120);
    context.fillStyle = '#f2c46d';
    context.fillRect(30, 30, 60, 60);
    return canvas.toDataURL('image/png').split(',')[1];
  });
  return { name: 'story.png', mimeType: 'image/png', buffer: Buffer.from(bytes, 'base64') };
}

async function addPrompt(page: Page, prompt: string, answer: string, everyone = false) {
  const story = page.getByRole('region', { name: 'My story' });
  // A new card gets the About me version that's selected (one switch at the top).
  if (everyone) await page.getByTestId('about-audience-public').click();
  await story.getByRole('button', { name: '+ Prompt' }).click();
  const form = story.getByRole('group', { name: 'Add a prompt' });
  await form.getByRole('button', { name: prompt, exact: true }).click();
  await form.getByRole('textbox').fill(answer);
  await form.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(form).toHaveCount(0);
  await expect(story.getByRole('status')).toContainText('Saved');
  if (everyone) await page.getByTestId('about-audience-met').click();
}

const order = (page: Page) => page.getByRole('region', { name: 'My story' }).locator('.story-row .story-prompt-text, .story-row .story-project strong, .story-row .story-photos')
  .evaluateAll((nodes) => nodes.map((node) => node.classList.contains('story-photos') ? 'photos' : node.textContent ?? ''));

test('own About me story: add, reorder by drag and keys, edit, delete, kept; project and photo open', async ({ page }) => {
  // A photo post of your own to highlight.
  await page.goto('/#posts');
  const composer = page.locator('#main-content [data-post-composer]');
  const chooser = page.waitForEvent('filechooser');
  await openPostAttachmentChooser(composer);
  await (await chooser).setFiles([await photo(page)]);
  await composer.getByRole('textbox').fill('Morning light at the canal');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.locator('#main-content [data-pinned-post]')).toContainText('Morning light at the canal');

  await page.goto('/profile');
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  const story = page.getByRole('region', { name: 'My story' });
  await expect(story.getByRole('heading', { name: 'My story' })).toBeVisible();
  // It sits after the home city and before your name.
  const regions = await page.locator('section[aria-label]').evaluateAll((nodes) => nodes.map((node) => node.getAttribute('aria-label')));
  expect(regions.indexOf('My story')).toBeGreaterThan(regions.indexOf('Home city'));
  expect(regions.indexOf('My story')).toBeLessThan(regions.indexOf('Your name'));

  await addPrompt(page, 'I’m happiest when…', 'Cycling along the river before the city wakes up.');
  await addPrompt(page, 'Ask me about…', 'Sourdough, bike repair and good benches.', true);
  await expect(story.getByText('Everyone')).toBeVisible();

  // A linked project (the demo profile is part of "An open sketchbook").
  await story.getByRole('button', { name: '+ Project' }).click();
  const projectForm = story.getByRole('group', { name: 'Link a project' });
  await projectForm.getByRole('button', { name: 'An open sketchbook' }).click();
  await projectForm.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(story.getByRole('button', { name: 'Open project An open sketchbook' })).toBeVisible();

  // A highlighted photo.
  await story.getByRole('button', { name: '+ Photos' }).click();
  const photoForm = story.getByRole('group', { name: 'Add photos' });
  await photoForm.getByRole('button', { name: 'Photo post: Morning light at the canal' }).click();
  await expect(photoForm.getByText('(1/6)')).toBeVisible();
  await photoForm.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(story.getByRole('button', { name: 'Open photo post: Morning light at the canal' })).toBeVisible();
  expect(await order(page)).toEqual(['I’m happiest when…', 'Ask me about…', 'An open sketchbook', 'photos']);

  // Keyboard: Move up, and ↓ on the handle.
  await story.getByRole('button', { name: 'Move up 1 photo' }).click();
  await expect.poll(() => order(page)).toEqual(['I’m happiest when…', 'Ask me about…', 'photos', 'An open sketchbook']);
  await story.getByRole('button', { name: 'Drag to reorder I’m happiest when…' }).press('ArrowDown');
  await expect.poll(() => order(page)).toEqual(['Ask me about…', 'I’m happiest when…', 'photos', 'An open sketchbook']);
  await expect(story.getByRole('button', { name: 'Move up Ask me about…' })).toBeDisabled();

  // Drag: the project card's handle above the photos.
  const handle = story.getByRole('button', { name: 'Drag to reorder Project An open sketchbook' });
  const photos = story.locator('.story-row[data-story-kind="photos"]');
  await photos.scrollIntoViewIfNeeded();
  await handle.scrollIntoViewIfNeeded();
  const from = (await handle.boundingBox())!;
  const target = (await photos.boundingBox())!;
  await page.mouse.move(from.x + from.width / 2, from.y + from.height / 2);
  await page.mouse.down();
  for (let step = 1; step <= 8; step++) {
    await page.mouse.move(from.x + from.width / 2, from.y + from.height / 2 + (target.y + 10 - from.y) * step / 8);
  }
  await page.mouse.up();
  await expect.poll(() => order(page)).toEqual(['Ask me about…', 'I’m happiest when…', 'An open sketchbook', 'photos']);
  // …and to the top with the keyboard.
  await story.getByRole('button', { name: 'Move up Project An open sketchbook' }).click();
  await expect.poll(() => order(page)).toEqual(['Ask me about…', 'An open sketchbook', 'I’m happiest when…', 'photos']);
  await story.getByRole('button', { name: 'Drag to reorder Project An open sketchbook' }).press('ArrowUp');
  await expect.poll(() => order(page)).toEqual(['An open sketchbook', 'Ask me about…', 'I’m happiest when…', 'photos']);

  // Edit an answer; delete a card.
  await story.getByRole('button', { name: 'Edit I’m happiest when…' }).click();
  const edit = story.getByRole('group', { name: 'Edit' });
  await edit.getByRole('textbox').fill('Swimming in a lake in the early morning.');
  await expect(edit.getByText('40/250')).toBeVisible();
  await edit.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(story.getByText('Swimming in a lake in the early morning.')).toBeVisible();
  await story.getByRole('button', { name: 'Delete Ask me about…' }).click();
  await expect(story.getByText('Sourdough, bike repair and good benches.')).toHaveCount(0);
  await expect(story.getByRole('status')).toContainText('Saved');

  // Kept across a reload, in order.
  await page.reload();
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect.poll(() => order(page)).toEqual(['An open sketchbook', 'I’m happiest when…', 'photos']);
  await expect(story.getByText('Swimming in a lake in the early morning.')).toBeVisible();

  // The photo opens its post; the project card opens the project.
  await story.getByRole('button', { name: 'Open photo post: Morning light at the canal' }).click();
  const sheet = page.getByRole('dialog', { name: 'Post' });
  await expect(sheet).toContainText('Morning light at the canal');
  await sheet.getByRole('button', { name: 'Close post' }).click();
  await expect(sheet).toHaveCount(0);
  await story.getByRole('button', { name: 'Open project An open sketchbook' }).click();
  await expect(page.getByRole('heading', { name: 'An open sketchbook' })).toBeVisible();
});
