import { expect, test, type Locator, type Page } from '@playwright/test';

/*
 * Composer media preview and photo editing (PostMediaViewer draft mode + PhotoEditor).
 * The composer preview runs on this device; a test build lets the spec stand in for the
 * background uploads (src/lib/backend/test-uploads.ts), so it sees exactly what the composer
 * would upload and which attachments it asks to AI-check. Only synthetic canvas photos are used.
 */

type Fake = { log: { added: { id: string }[]; discarded: string[]; checked: string[] } };

async function installUploads(page: Page) {
  await page.addInitScript(() => {
    const entries = new Map<string, { item: unknown; state: object; ai?: object }>();
    const listeners = new Set<() => void>();
    const log = { added: [] as unknown[], discarded: [] as string[], checked: [] as string[] };
    const emit = () => listeners.forEach((listener) => listener());
    const discard = (id: string) => { if (entries.delete(id)) { log.discarded.push(id); emit(); } };
    (window as unknown as { __socialhubComposerUploads: unknown }).__socialhubComposerUploads = {
      log,
      add(item: { id: string }) {
        if (entries.has(item.id)) return;
        entries.set(item.id, { item, state: { phase: 'uploaded', done: 1, total: 1 } });
        log.added.push(item);
        emit();
      },
      state: (id: string) => entries.get(id)?.state,
      subscribe(listener: () => void) { listeners.add(listener); return () => listeners.delete(listener); },
      discard,
      discardAll() { for (const id of [...entries.keys()]) discard(id); },
      checkAi(id: string) {
        const entry = entries.get(id);
        if (!entry || entry.ai) return;
        log.checked.push(id);
        entry.ai = { phase: 'done', ai: false };
        emit();
      },
      clearAi(id: string) { const entry = entries.get(id); if (entry) delete entry.ai; },
      ai: (id: string) => entries.get(id)?.ai,
    };
  });
}

/** A 600×400 PNG: left half teal, right half amber, a small dark square near the top left. */
async function photo(page: Page, width = 600, height = 400) {
  const bytes = await page.evaluate(({ width, height }) => {
    const canvas = Object.assign(document.createElement('canvas'), { width, height });
    const context = canvas.getContext('2d')!;
    context.fillStyle = '#2a8a80';
    context.fillRect(0, 0, width / 2, height);
    context.fillStyle = '#e8b04a';
    context.fillRect(width / 2, 0, width / 2, height);
    context.fillStyle = '#1c1c3a';
    context.fillRect(40, 40, 60, 60);
    return canvas.toDataURL('image/png').split(',')[1];
  }, { width, height });
  return { name: 'synthetic.png', mimeType: 'image/png', buffer: Buffer.from(bytes, 'base64') };
}

const PROPS = encodeURIComponent(JSON.stringify({ preview: { publicAudience: true, audience: 'public' } }));

async function openComposer(page: Page, width = 600, height = 400) {
  await installUploads(page);
  await page.goto(`/dev/preview/PostComposer?chrome=0&props=${PROPS}`);
  const form = page.getByRole('form', { name: 'Create a post' });
  await expect(form).toBeVisible();
  await form.locator('input[data-post-attachment]').setInputFiles(await photo(page, width, height));
  await expect(form.getByAltText('Photo preview')).toHaveCount(1);
  await expect.poll(() => added(page).then((items) => items.length)).toBe(1);
  return form;
}

const added = (page: Page) => page.evaluate(() =>
  ((window as unknown as { __socialhubComposerUploads: Fake }).__socialhubComposerUploads.log.added.map(({ id }) => id)));
const log = (page: Page) => page.evaluate(() => {
  const { log } = (window as unknown as { __socialhubComposerUploads: Fake }).__socialhubComposerUploads;
  return { added: log.added.map(({ id }) => id), discarded: [...log.discarded], checked: [...log.checked] };
});

/** The uploaded variants of one attachment: size, a few sampled pixels and a coarse fingerprint. */
async function uploaded(page: Page, index = -1) {
  return page.evaluate(async (index) => {
    const { log } = (window as unknown as { __socialhubComposerUploads: { log: { added: { id: string; file: Blob; feed?: Blob; thumbnail: Blob; width: number; height: number }[] } } }).__socialhubComposerUploads;
    const item = log.added.at(index)!;
    const read = async (blob: Blob) => {
      const bitmap = await createImageBitmap(blob);
      const canvas = Object.assign(document.createElement('canvas'), { width: bitmap.width, height: bitmap.height });
      const context = canvas.getContext('2d', { willReadFrequently: true })!;
      context.drawImage(bitmap, 0, 0);
      const at = (x: number, y: number) => Array.from(context.getImageData(Math.floor(x * (bitmap.width - 1)), Math.floor(y * (bitmap.height - 1)), 1, 1).data.slice(0, 3));
      const small = Object.assign(document.createElement('canvas'), { width: 8, height: 8 });
      small.getContext('2d')!.drawImage(bitmap, 0, 0, 8, 8);
      const fingerprint = Array.from(small.getContext('2d')!.getImageData(0, 0, 8, 8).data).filter((_, i) => i % 4 !== 3);
      const all = context.getImageData(0, 0, bitmap.width, bitmap.height).data;
      let sum = 0, spread = 0;
      for (let i = 0; i < all.length; i += 4) {
        sum += (all[i] + all[i + 1] + all[i + 2]) / 3;
        spread = Math.max(spread, Math.max(all[i], all[i + 1], all[i + 2]) - Math.min(all[i], all[i + 1], all[i + 2]));
      }
      // Where the teal half meets the amber half, on a row near the top and one near the bottom.
      const edge = (y: number) => {
        const row = context.getImageData(0, Math.floor(y * (bitmap.height - 1)), bitmap.width, 1).data;
        for (let x = 0; x < bitmap.width; x++) if (row[x * 4] > 150) return x;
        return -1;
      };
      return { width: bitmap.width, height: bitmap.height, edges: [edge(0.2), edge(0.8)], at: { topLeft: at(0.25, 0.08), topRight: at(0.75, 0.08), bottomLeft: at(0.25, 0.92), bottomRight: at(0.75, 0.92) }, fingerprint, mean: sum / (all.length / 4), spread };
    };
    return { id: item.id, width: item.width, height: item.height, type: item.file.type, file: await read(item.file), feed: item.feed ? await read(item.feed) : null, thumbnail: await read(item.thumbnail) };
  }, index);
}

const close = (a: number[], b: number[], tolerance: number) => a.every((value, i) => Math.abs(value - b[i]) <= tolerance);
const distance = (a: number[], b: number[]) => a.reduce((sum, value, i) => sum + Math.abs(value - b[i]), 0) / a.length;

async function openEditor(page: Page, form: Locator) {
  await form.getByRole('button', { name: 'Open photo preview' }).click();
  const viewer = page.getByRole('dialog', { name: 'Attachment preview' });
  await expect(viewer).toBeVisible();
  await viewer.getByRole('button', { name: 'Edit' }).click();
  const editor = page.getByRole('dialog', { name: 'Edit photo' });
  await expect(editor).toBeVisible();
  await expect(editor.locator('.photo-editor-area[data-ready]')).toBeVisible();
  return { viewer, editor };
}

/** Press Done and wait until the edited attachment has been prepared and handed to the upload. */
async function finish(page: Page, editor: Locator, form: Locator) {
  const before = (await added(page)).length;
  await editor.getByRole('button', { name: 'Done' }).click();
  await expect(editor).toHaveCount(0);
  await expect.poll(() => added(page).then((items) => items.length), { timeout: 15000 }).toBe(before + 1);
  await expect(form.locator('[data-applying]')).toHaveCount(0);
}

test('a composer tile opens the post viewer without post actions, and it zooms', async ({ page }) => {
  const form = await openComposer(page);
  const tile = form.getByRole('button', { name: 'Open photo preview' });
  const box = (await tile.boundingBox())!;
  expect(box.width).toBeGreaterThanOrEqual(44);
  expect(box.height).toBeGreaterThanOrEqual(44);
  await tile.click();
  const viewer = page.getByRole('dialog', { name: 'Attachment preview' });
  await expect(viewer).toBeVisible();
  await expect(viewer.getByRole('button', { name: /Like post|Show comments/ })).toHaveCount(0);
  await expect(viewer.locator('footer .author')).toHaveCount(0);
  await expect(viewer.getByRole('button', { name: 'Edit' })).toBeVisible();
  const stage = viewer.getByRole('group', { name: 'Fullscreen media surface' });
  await expect(stage).toHaveAttribute('data-zoom', '1');
  await expect.poll(() => viewer.locator('.stage img').evaluate((image: HTMLImageElement) => image.naturalWidth)).toBe(600);
  const rect = (await stage.boundingBox())!;
  await page.mouse.dblclick(rect.x + rect.width / 2, rect.y + rect.height * 0.4);
  await expect(stage).toHaveAttribute('data-zoom', '2.5');
  await page.mouse.dblclick(rect.x + rect.width / 2, rect.y + rect.height * 0.4);
  await expect(stage).toHaveAttribute('data-zoom', '1');
  // Focus stays in the viewer; Escape closes it.
  await page.keyboard.press('Tab');
  expect(await viewer.evaluate((dialog) => dialog.contains(document.activeElement))).toBe(true);
  await page.keyboard.press('Escape');
  await expect(viewer).toHaveCount(0);
});

test('each crop preset gives the uploaded photo its aspect; re-editing starts from the saved settings', async ({ page }) => {
  const form = await openComposer(page);
  const original = await uploaded(page);
  expect(original.file).toMatchObject({ width: 600, height: 400 });
  for (const [preset, ratio] of [['Square', 1], ['4:5', 0.8], ['16:9', 16 / 9], ['Free', 1.5]] as const) {
    const { editor, viewer } = await openEditor(page, form);
    if (preset !== 'Square') {
      // The previous preset is still chosen: the edit is reopened from the original and its settings.
      await expect(editor.getByRole('button', { name: preset === '4:5' ? 'Square' : preset === '16:9' ? '4:5' : '16:9', exact: true })).toHaveAttribute('aria-pressed', 'true');
    }
    await editor.getByRole('button', { name: preset, exact: true }).click();
    await expect(editor.getByRole('button', { name: preset, exact: true })).toHaveAttribute('aria-pressed', 'true');
    await finish(page, editor, form);
    const result = await uploaded(page);
    expect(Math.abs(result.file.width / result.file.height - ratio)).toBeLessThan(0.02);
    expect(Math.abs(result.thumbnail.width / result.thumbnail.height - ratio)).toBeLessThan(0.03);
    // The crop is made from the original's pixels, at its resolution (never upscaled).
    expect(Math.max(result.file.width, result.file.height)).toBeLessThanOrEqual(600);
    await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();
    await expect(viewer).toHaveCount(0);
  }
  // Free on the whole photo is the original again.
  const back = await uploaded(page);
  expect(back.file).toMatchObject({ width: 600, height: 400 });
  expect(distance(back.file.fingerprint, original.file.fingerprint)).toBeLessThan(2);
});

test('rotate 90° turns the uploaded photo clockwise; straighten tilts it at the same size', async ({ page }) => {
  const form = await openComposer(page);
  const original = await uploaded(page);
  let { editor, viewer } = await openEditor(page, form);
  await editor.getByRole('button', { name: 'Rotate 90°' }).click();
  await finish(page, editor, form);
  const turned = await uploaded(page);
  expect(turned.file).toMatchObject({ width: 400, height: 600 });
  // Clockwise: the teal left half is now on top, the amber right half below.
  expect(close(turned.file.at.topLeft, [0x2a, 0x8a, 0x80], 14)).toBe(true);
  expect(close(turned.file.at.bottomRight, [0xe8, 0xb0, 0x4a], 14)).toBe(true);
  await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();

  ({ editor, viewer } = await openEditor(page, form));
  // Back to upright, then straighten by 12°.
  for (let i = 0; i < 3; i++) await editor.getByRole('button', { name: 'Rotate 90°' }).click();
  const straighten = editor.getByRole('slider', { name: 'Straighten' });
  await straighten.fill('12');
  await expect(straighten).toHaveAttribute('aria-valuetext', '12°');
  await finish(page, editor, form);
  const tilted = await uploaded(page);
  expect(tilted.file).toMatchObject({ width: 600, height: 400 });
  // Upright, the halves meet in the same column top and bottom; tilted clockwise, the top of
  // that line leans right of its bottom.
  expect(Math.abs(original.file.edges[0] - original.file.edges[1])).toBeLessThanOrEqual(2);
  expect(tilted.file.edges[0] - tilted.file.edges[1]).toBeGreaterThan(40);
});

test('adjustments and a filter change the uploaded pixels; Reset restores the original', async ({ page }) => {
  const form = await openComposer(page);
  const original = await uploaded(page);
  let { editor, viewer } = await openEditor(page, form);
  await editor.getByRole('tab', { name: 'Adjust' }).click();
  for (const name of ['Brightness', 'Contrast', 'Saturation', 'Warmth']) await expect(editor.getByRole('slider', { name })).toBeVisible();
  await editor.getByRole('slider', { name: 'Brightness' }).fill('40');
  await finish(page, editor, form);
  const brighter = await uploaded(page);
  expect(brighter.file.mean).toBeGreaterThan(original.file.mean + 20);
  expect(brighter.feed!.mean).toBeGreaterThan(original.feed!.mean + 20);
  await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();

  ({ editor, viewer } = await openEditor(page, form));
  await editor.getByRole('tab', { name: 'Adjust' }).click();
  await expect(editor.getByRole('slider', { name: 'Brightness' })).toHaveValue('40');
  await editor.getByRole('slider', { name: 'Brightness' }).fill('0');
  await editor.getByRole('tab', { name: 'Filters' }).click();
  await editor.getByRole('button', { name: 'Mono' }).click();
  await expect(editor.getByRole('slider', { name: 'Mono strength' })).toHaveValue('100');
  await finish(page, editor, form);
  const mono = await uploaded(page);
  expect(original.file.spread).toBeGreaterThan(100);
  expect(mono.file.spread).toBeLessThan(12);
  expect(mono.thumbnail.spread).toBeLessThan(12);
  await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();

  ({ editor, viewer } = await openEditor(page, form));
  await editor.getByRole('tab', { name: 'Filters' }).click();
  await editor.getByRole('slider', { name: 'Mono strength' }).fill('50');
  await finish(page, editor, form);
  const half = await uploaded(page);
  expect(half.file.spread).toBeGreaterThan(mono.file.spread + 30);
  expect(half.file.spread).toBeLessThan(original.file.spread - 30);
  await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();

  ({ editor, viewer } = await openEditor(page, form));
  await editor.getByRole('button', { name: 'Reset' }).click();
  await expect(editor.getByRole('button', { name: 'Reset' })).toBeDisabled();
  await finish(page, editor, form);
  const reset = await uploaded(page);
  expect(reset.file).toMatchObject({ width: 600, height: 400 });
  expect(distance(reset.file.fingerprint, original.file.fingerprint)).toBeLessThan(1);
  expect(close(reset.file.at.topRight, original.file.at.topRight, 2)).toBe(true);
});

test('no AI check while drafting, also after an edit; the replaced photo is discarded', async ({ page }) => {
  // Owner, 19 Dec 2026: pictures go to the checks only once Post is pressed with Everyone
  // (post-uploads.ts `ready`, tests/unit/post-uploads-ai.spec.ts), never from the open draft.
  const form = await openComposer(page);
  const first = (await added(page))[0];
  const original = await uploaded(page);
  const { editor } = await openEditor(page, form);
  await editor.getByRole('tab', { name: 'Filters' }).click();
  await editor.getByRole('button', { name: 'Vintage' }).click();
  await finish(page, editor, form);
  const edited = await uploaded(page);
  expect(edited.id).not.toBe(first);
  expect(distance(edited.file.fingerprint, original.file.fingerprint)).toBeGreaterThan(5);
  await expect.poll(() => log(page)).toEqual({ added: [first, edited.id], discarded: [first], checked: [] });
});

test('Cancel and Escape leave the attachment as it was', async ({ page }) => {
  const form = await openComposer(page);
  let { editor } = await openEditor(page, form);
  await editor.getByRole('button', { name: 'Square', exact: true }).click();
  await editor.getByRole('button', { name: 'Cancel' }).click();
  await expect(editor).toHaveCount(0);
  await expect(page.getByRole('dialog', { name: 'Attachment preview' })).toBeVisible();
  await page.getByRole('dialog', { name: 'Attachment preview' }).getByRole('button', { name: 'Edit' }).click();
  editor = page.getByRole('dialog', { name: 'Edit photo' });
  await expect(editor.getByRole('button', { name: 'Free', exact: true })).toHaveAttribute('aria-pressed', 'true');
  // The image moves with the keyboard while the crop frame stays fixed.
  const crop = editor.getByRole('group', { name: /Crop area/ });
  await editor.getByRole('button', { name: '16:9', exact: true }).click();
  const bounds = await crop.boundingBox();
  const before = await crop.getAttribute("data-y");
  await crop.focus();
  await page.keyboard.press('ArrowUp');
  await expect(crop).not.toHaveAttribute("data-y", before!);
  expect(await crop.boundingBox()).toEqual(bounds);
  await page.keyboard.press('Escape');
  await expect(editor).toHaveCount(0);
  expect(await added(page)).toHaveLength(1);
});

test('double-click zooms and mouse drag follows the image; export uses the original pixels', async ({ page }) => {
  const form = await openComposer(page, 1800, 1200);
  const { editor } = await openEditor(page, form);
  const crop = editor.getByRole('group', { name: /Crop area/ });
  const bounds = (await crop.boundingBox())!;
  const x = bounds.x + bounds.width / 2;
  const y = bounds.y + bounds.height / 2;
  await page.mouse.dblclick(x, y);
  await expect(crop).toHaveAttribute('data-zoom', '2');
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x - bounds.width * 0.6, y, { steps: 10 });
  await expect(crop).toHaveAttribute('data-x', '0.5');
  await page.mouse.move(x - bounds.width * 0.5, y, { steps: 4 });
  expect(Number(await crop.getAttribute('data-x'))).toBeLessThan(0.5);
  await page.mouse.up();
  expect(await crop.boundingBox()).toEqual(bounds);

  await finish(page, editor, form);
  const result = await uploaded(page);
  expect(result.file).toMatchObject({ width: 900, height: 600 });
  expect(close(result.file.at.topRight, [0xe8, 0xb0, 0x4a], 14)).toBe(true);
});
