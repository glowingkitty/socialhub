/**
 * Photos and videos in chats against the real server and the WASM core
 * (docs/specs/chat-media.md): the sender's device prepares the sizes and the core uploads each as
 * encrypted chunks; the recipient's bubble shows the thumbs, the viewer opens, and both download
 * the identical decrypted file. No request carries an image or video in plaintext.
 */
import { expect, test, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { proofCaptions } from './proof';
import { account, openAccount, signUp, type Account, entitle } from './backend';

const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await openAccount(sender);
  await sending.getByText('Connections and sharing', { exact: true }).click();
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await openAccount(recipient);
  await receiving.getByText('Connections and sharing', { exact: true }).click();
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

async function photo(page: Page, name: string, width: number, height: number) {
  const data = await page.evaluate(({ width, height }) => {
    const canvas = Object.assign(document.createElement('canvas'), { width, height });
    const c = canvas.getContext('2d')!;
    c.fillStyle = '#ae5136';
    c.fillRect(0, 0, width, height);
    c.fillStyle = '#f2dfd2';
    c.fillRect(width / 4, height / 4, width / 2, height / 2);
    return canvas.toDataURL('image/jpeg', 0.9).split(',')[1];
  }, { width, height });
  return { name, mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

async function download(page: Page) {
  const viewer = page.getByRole('dialog', { name: 'Fullscreen chat media' });
  const pending = page.waitForEvent('download');
  await viewer.getByRole('button', { name: 'Download' }).click();
  const saved = await pending;
  return { name: saved.suggestedFilename(), bytes: await readFile((await saved.path())!) };
}

test('two accounts exchange photos and a video: thumbs, viewer, identical downloads, nothing in plaintext', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const alice = account('cmalice');
  const bob = account('cmbob');
  const other = await browser.newContext();
  try {
    const bobPage = await other.newPage();
    await signUp(page, alice);
    await signUp(bobPage, bob);
    for (const a of [alice, bob]) {
      await entitle(a);
    }
    await connect(page, bobPage, alice, bob);
    const bodies: Buffer[] = [];
    for (const p of [page, bobPage]) p.on('request', (req) => { const b = req.postDataBuffer(); if (b) bodies.push(b); });

    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(bob.username) }).click();
    await messages(page).waitFor();
    const files = [await photo(page, 'harbour.jpg', 1600, 1200), await photo(page, 'tower.jpg', 900, 1600),
      { name: 'clip.mp4', mimeType: 'video/mp4', buffer: await readFile(new URL('../fixtures/video/h264.mp4', import.meta.url)) }];
    await page.getByLabel('Choose an attachment').setInputFiles(files);
    const composer = page.getByRole('dialog', { name: `Send to ${bob.username}` });
    await expect(composer.getByText('Kept in the chat')).toBeVisible();
    await composer.getByRole('button', { name: 'Preview attachment 2' }).click();
    await composer.getByRole('button', { name: 'Crop and rotate' }).click();
    const editor = page.getByRole('dialog', { name: 'Edit photo' });
    await editor.getByRole('button', { name: 'Square' }).click();
    await editor.getByRole('button', { name: 'Rotate 90°' }).click();
    await editor.getByRole('button', { name: 'Done' }).click();
    await expect.poll(() => composer.getByRole('img', { name: 'Photo preview' }).evaluate((img: HTMLImageElement) => [img.naturalWidth, img.naturalHeight])).toEqual([900, 900]);
    await composer.getByRole('button', { name: 'Draw', exact: true }).click();
    await editor.getByRole('button', { name: 'Red', exact: true }).click();
    const board = editor.getByRole('group', { name: 'Drawing canvas' });
    await board.focus();
    await page.keyboard.press('+');
    await expect(board).toHaveAttribute('data-zoom', '1.25');
    const sketch = (await board.boundingBox())!;
    await page.mouse.move(sketch.x + sketch.width * 0.3, sketch.y + sketch.height * 0.5);
    await page.mouse.down();
    await page.mouse.move(sketch.x + sketch.width * 0.7, sketch.y + sketch.height * 0.5, { steps: 10 });
    await page.mouse.up();
    await editor.getByRole('button', { name: 'Undo drawing' }).click();
    await expect(board.locator('polyline')).toHaveCount(0);
    await editor.getByRole('button', { name: 'Redo drawing' }).click();
    await expect(board.locator('polyline')).toHaveCount(1);
    await page.screenshot({ path: info.outputPath('photo-editor-drawing.png') });
    captions.endStep('Alice draws on the cropped photo, zooms in, and restores a stroke.');
    await editor.getByRole('button', { name: 'Done' }).click();
    await composer.getByRole('button', { name: 'Add a sketch' }).click();
    const sketchEditor = page.getByRole('dialog', { name: 'Sketch' });
    const canvas = (await sketchEditor.locator('.drawing-paper').boundingBox())!;
    await page.mouse.move(canvas.x + canvas.width * 0.2, canvas.y + canvas.height * 0.2);
    await page.mouse.down();
    await page.mouse.move(canvas.x + canvas.width * 0.7, canvas.y + canvas.height * 0.65, { steps: 12 });
    await page.mouse.up();
    await sketchEditor.getByRole('button', { name: 'Add sketch' }).click();
    await expect(composer.getByRole('button', { name: 'Preview attachment 4' })).toBeVisible();
    await composer.getByRole('textbox', { name: 'Caption' }).fill('Harbour walk');
    await composer.getByRole('button', { name: 'Send', exact: true }).click();
    // The sender sees the bubble at once with upload progress, then the sent message.
    const mine = messages(page).locator('.cm-grid[data-count="4"]').last();
    await expect(mine).toBeVisible({ timeout: 60_000 });
    await expect(messages(page).locator('.cm-upload')).toHaveCount(0, { timeout: 120_000 });
    captions.endStep('Alice sends two photos, a video and a sketch; her device prepares and encrypts every size.');

    await bobPage.goto('/#chats');
    await bobPage.getByRole('button', { name: new RegExp(`^Open conversation with ${alice.username}`) }).first().click();
    const grid = messages(bobPage).locator('.cm-grid[data-count="4"]').last();
    await expect(grid).toBeVisible({ timeout: 30_000 });
    const size = async () => { const b = (await grid.boundingBox())!; return { width: b.width, height: b.height }; };
  const before = await size();
    await expect(grid.locator('.cm-tile[data-state="ready"]')).toHaveCount(4, { timeout: 60_000 });
    expect(await size()).toEqual(before);
    await expect(grid.locator('.cm-duration')).toBeVisible();
    await expect(messages(bobPage).getByText('Harbour walk')).toBeVisible();
    captions.endStep('Bob sees the thumbnails at their final size, the video with its duration.');

    await grid.getByRole('button', { name: /^Open photo 1 of 4/ }).click();
    const viewer = bobPage.getByRole('dialog', { name: 'Fullscreen chat media' });
    await expect(viewer.getByText(/1 of 4/)).toBeVisible();
    await viewer.getByRole('button', { name: 'Next media' }).click();
    await expect(viewer.getByText(/2 of 4/)).toBeVisible();
    await expect.poll(() => viewer.getByRole('img', { name: /^Photo/ }).evaluate((image: HTMLImageElement) => {
      if (!image.complete || image.naturalWidth < 100) return null;
      const canvas = Object.assign(document.createElement('canvas'), { width: image.naturalWidth, height: image.naturalHeight });
      const ctx = canvas.getContext('2d')!;
      ctx.drawImage(image, 0, 0);
      const [r, g, b] = ctx.getImageData(canvas.width / 2, canvas.height / 2, 1, 1).data;
      return { square: canvas.width === canvas.height, redStroke: r > 190 && g < 95 && b < 130 };
    })).toEqual({ square: true, redStroke: true });
    await viewer.getByRole('button', { name: 'Previous media' }).click();
    const bobs = await download(bobPage);
    expect(bobs.name).toBe('harbour.jpg');
    expect(bobs.bytes.subarray(0, 2)).toEqual(Buffer.from([0xff, 0xd8]));
    await bobPage.keyboard.press('Escape');
    captions.endStep('Bob opens the viewer, swipes, and downloads the decrypted photo.');

    await messages(page).locator('.cm-grid[data-count="4"]').last().getByRole('button', { name: /^Open photo 1 of 4/ }).click();
    const alices = await download(page);
    expect(alices.bytes.equals(bobs.bytes)).toBe(true);

    const receivedVideo = grid.getByRole('button', { name: /^Open video/ });
    await receivedVideo.click();
    const decryptedVideo = viewer.locator('video');
    await expect(decryptedVideo).toHaveAttribute('data-ready', 'true');
    await expect.poll(() => decryptedVideo.evaluate((element: HTMLVideoElement) => element.currentTime)).toBeGreaterThan(0);
    await bobPage.screenshot({ path: info.outputPath('recipient-video.png') });
    captions.endStep('Bob plays the decrypted video in the chat viewer.');

    // Nothing that went to the server is a JPEG or an MP4 in the clear.
    for (const body of bodies) {
      // Long markers, so random ciphertext can't match by chance: the JFIF header of a canvas
      // JPEG and the MP4 brands.
      expect(body.includes(Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46])), 'a plaintext JPEG reached the server').toBe(false);
      for (const brand of ['ftypiso', 'ftypmp4', 'ftypavc']) expect(body.includes(Buffer.from(brand)), 'a plaintext MP4 reached the server').toBe(false);
      expect(body.includes(Buffer.from('Harbour walk')), 'a caption reached the server in plaintext').toBe(false);
      expect(body.includes(Buffer.from('harbour.jpg')), 'a file name reached the server').toBe(false);
      expect(body.includes(Buffer.from('e32f49')), 'drawing vectors reached the server in plaintext').toBe(false);
    }
    await captions.save();
  } finally {
    await other.close();
  }
});

test('encrypted message actions and media lifetimes across three browser contexts @phone', async ({ browser, page, context }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const [alice, bob, carol] = ['msgalice', 'msgbob', 'msgcarol'].map(account);
  const width = page.viewportSize()!.width;
  const remote = await browser.newContext(width < 500 ? { hasTouch: true, isMobile: true, viewport: { width: 390, height: 844 } } : {});
  const third = await browser.newContext();
  try {
    await context.grantPermissions(['clipboard-read', 'clipboard-write']);
    const bobPage = await remote.newPage();
    const carolPage = await third.newPage();
    await signUp(page, alice);
    await signUp(bobPage, bob);
    await signUp(carolPage, carol);
    for (const account of [alice, bob, carol]) {
      await entitle(account);
    }
    await connect(page, bobPage, alice, bob);
    await connect(page, carolPage, alice, carol);
    const packets: Buffer[] = [];
    for (const p of [page, bobPage, carolPage]) p.on('request', (req) => {
      if (!req.url().includes('/messages') && !req.url().includes('/media/')) return;
      const body = req.postDataBuffer();
      if (body) packets.push(body);
    });
    async function start(p: Page, peer: Account) {
      await p.goto('/#chats');
      await p.getByRole('button', { name: 'Start a new chat' }).click();
      await p.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(peer.username) }).click();
      await messages(p).waitFor();
    }
    const row = (p: Page, text: string) => messages(p).locator('.chat-message-row')
      .filter({ has: p.locator('p[data-component=MessageBubble]').filter({ hasText: text }) }).last();
    const action = async (target: ReturnType<typeof row>, label: string) => {
      await target.click({ button: 'right' });
      await target.page().getByRole('dialog', { name: 'Message actions' }).getByRole('button', { name: label, exact: true }).click();
    };
    const field = (p: Page) => p.getByRole('textbox', { name: 'Message', exact: true });
    const text = async (p: Page, value: string) => { await field(p).fill(value); await field(p).press('Enter'); };

    await start(page, carol);
    await text(page, 'Second private destination');
    await expect(row(page, 'Second private destination')).toBeVisible();
    await start(bobPage, alice);
    await text(bobPage, 'Opening the direct conversation');
    await page.goto('/#chats');
    await page.getByRole('button', { name: new RegExp(`^Open conversation with ${bob.username}`) }).first().click();
    await text(page, 'Meet by the blue gate');
    const original = row(bobPage, 'Meet by the blue gate');
    await expect(original).toBeVisible();
    await page.bringToFront();
    await action(row(page, 'Meet by the blue gate'), 'Copy');
    await expect.poll(() => page.evaluate(() => navigator.clipboard.readText())).toBe('Meet by the blue gate');
    await action(original, 'Reply');
    await expect(bobPage.getByRole('button', { name: new RegExp(`Reply to ${alice.username} Meet by the blue gate`) })).toBeVisible();
    await text(bobPage, 'I will bring tools');
    await row(bobPage, 'I will bring tools').getByRole('button', { name: /Meet by the blue gate/ }).click();
    await expect(original).toBeInViewport();
    await action(row(page, 'Meet by the blue gate'), 'Edit');
    const edit = page.getByRole('dialog', { name: 'Edit message' });
    await edit.getByRole('textbox').fill('Meet by the red gate');
    await edit.getByRole('button', { name: 'Save edit' }).click();
    const editedTime = row(bobPage, 'Meet by the red gate').locator('time');
    await expect(editedTime).toHaveText(/^\d.* · Edited$/);
    await expect(editedTime).toHaveAttribute('datetime', /^\d{4}-\d{2}-\d{2}T/);
    await action(row(bobPage, 'Meet by the red gate'), 'Pin');
    await expect(page.getByRole('button', { name: 'Jump to pinned message' })).toContainText('Meet by the red gate');
    await page.getByRole('button', { name: 'Jump to pinned message' }).click();
    await expect(row(page, 'Meet by the red gate')).toBeInViewport();
    const sendReaction = /\/chats\/[^/]+\/messages(?:\?.*)?$/;
    let held = false;
    let release!: () => void;
    const reply = new Promise<void>((resolve) => { release = resolve; });
    const mine = row(bobPage, 'Meet by the red gate').getByRole('button', { name: 'Remove your ❤️ reaction (1)' });
    const bobMenu = bobPage.getByRole('dialog', { name: 'Message actions' });
    const handlers: Promise<void>[] = [];
    await bobPage.context().route(sendReaction, (route) => {
      const handled = (async () => {
        if (route.request().method() === 'POST') { held = true; await reply; }
        await route.continue();
      })();
      handlers.push(handled);
      return handled;
    });
    try {
      await action(row(bobPage, 'Meet by the red gate'), 'Heart');
      await expect.poll(() => held).toBe(true);
      await expect(mine).toBeVisible();
      await expect(bobMenu).toHaveCount(0);
      await expect(row(page, 'Meet by the red gate').getByRole('button', { name: /1 reactions/ })).toHaveCount(0);
      await row(bobPage, 'Meet by the red gate').click({ button: 'right' });
      await expect(bobMenu.getByRole('button', { name: 'Heart' })).toHaveAttribute('aria-pressed', 'true');
      await bobPage.keyboard.press('Escape');
      await expect(bobMenu).toHaveCount(0);
    } finally {
      release();
      // Let held requests continue before unrouting; unroute would otherwise handle them first.
      await Promise.allSettled(handlers);
      await bobPage.context().unroute(sendReaction);
    }
    const heart = row(page, 'Meet by the red gate').getByRole('button', { name: /1 reactions/ });
    await heart.click();
    await expect(page.getByRole('dialog', { name: 'Reactions' })).toContainText(bob.username);
    await page.getByRole('dialog', { name: 'Reactions' }).getByRole('button', { name: 'Close' }).click();
    await action(row(bobPage, 'Meet by the red gate'), 'Heart');
    await expect(mine).toHaveCount(0);
    await expect(heart).toHaveCount(0);
    captions.endStep('A reply jumps to the original. The other account sees an edit, a pin, and a reaction.');

    await action(row(page, 'Meet by the red gate'), 'Select messages');
    await row(page, 'I will bring tools').getByRole('checkbox', { name: 'Select message' }).click();
    const selection = page.getByLabel('Message selection');
    await expect(selection).toContainText('2 selected');
    await selection.getByRole('button', { name: 'Forward' }).click();
    const forwarding = page.getByRole('dialog', { name: 'Forward messages' });
    await forwarding.getByRole('searchbox').fill(carol.username);
    await forwarding.getByRole('checkbox', { name: carol.username }).check();
    await forwarding.getByRole('searchbox').fill(bob.username);
    await forwarding.getByRole('checkbox', { name: bob.username }).check();
    await forwarding.getByRole('button', { name: 'Forward', exact: true }).click();
    await expect(forwarding).toHaveCount(0);
    await expect(row(bobPage, 'Meet by the red gate').getByText('Forwarded')).toBeVisible();
    await carolPage.goto('/#chats');
    await carolPage.getByRole('button', { name: new RegExp(`^Open conversation with ${alice.username}`) }).first().click();
    await expect(row(carolPage, 'Meet by the red gate').getByText('Forwarded')).toBeVisible();
    await text(page, 'Copy bulk one');
    await text(page, 'Copy bulk two');
    await action(row(page, 'Copy bulk one'), 'Select messages');
    await row(page, 'Copy bulk two').getByRole('checkbox', { name: 'Select message' }).click();
    await page.bringToFront();
    await selection.getByRole('button', { name: 'Copy' }).click();
    await expect.poll(() => page.evaluate(() => navigator.clipboard.readText())).toBe('Copy bulk one\nCopy bulk two');
    await action(row(page, 'Copy bulk one'), 'Select messages');
    await row(page, 'Copy bulk two').getByRole('checkbox', { name: 'Select message' }).click();
    await selection.getByRole('button', { name: 'Delete' }).click();
    await page.getByRole('button', { name: 'Delete for me' }).click();
    await expect(row(page, 'Copy bulk one')).toHaveCount(0);
    await expect(row(page, 'Copy bulk two')).toHaveCount(0);
    await text(page, 'Delete this for everyone');
    await action(row(page, 'Delete this for everyone'), 'Delete');
    await page.getByRole('button', { name: 'Delete for everyone' }).click();
    await expect(row(bobPage, 'This message was deleted')).toBeVisible();
    // Bob can see the deletion before Alice's dialog has closed, and nobody types behind an open dialog.
    await expect(page.getByRole('dialog', { name: 'Delete messages' })).toHaveCount(0);
    await text(page, 'Delete this for my account');
    await action(row(page, 'Delete this for my account'), 'Delete');
    await page.getByRole('button', { name: 'Delete for me' }).click();
    await expect(row(page, 'Delete this for my account')).toHaveCount(0);
    await expect(row(bobPage, 'Delete this for my account')).toBeVisible();
    captions.endStep('Bulk forwarding reaches both destinations. Delete for me and delete for everyone have different scopes.');

    const image = await photo(page, 'secret-snapshot.jpg', 360, 240);
    const sendDisappearing = async (choice: string) => {
      await page.getByLabel('Choose an attachment').setInputFiles(image);
      const composer = page.getByRole('dialog', { name: /^Send to / });
      await composer.getByRole('button', { name: 'Media timer' }).click();
      await composer.getByRole('button', { name: choice, exact: true }).click();
      await composer.getByRole('textbox', { name: 'Caption' }).fill('Secret disappearing caption');
      await composer.getByRole('button', { name: 'Send', exact: true }).click();
      await expect(composer).toHaveCount(0);
    };
    await sendDisappearing('View once');
    const once = messages(bobPage).getByRole('button', { name: 'View once' });
    await expect(once.locator('img')).toHaveCSS('filter', /blur/);
    await expect(once.locator('span')).toHaveText('🔥');
    await once.click();
    const viewer = bobPage.getByRole('dialog', { name: 'Fullscreen chat media' });
    await expect(viewer.getByRole('img', { name: /^Photo/ })).toBeVisible();
    await expect(viewer.getByRole('button', { name: 'Download' })).toHaveCount(0);
    await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();
    const viewed = messages(bobPage).locator('.chat-message-row').filter({ hasText: 'Viewed' }).last();
    await expect(viewed).toBeVisible();
    await viewed.click({ button: 'right' });
    await expect(bobPage.getByRole('dialog', { name: 'Message actions' }).getByRole('button', { name: 'Forward' })).toHaveCount(0);
    await bobPage.keyboard.press('Escape');
    await sendDisappearing('Keep for 10 seconds after opening');
    await messages(bobPage).getByRole('button', { name: 'Timed media' }).click();
    await expect(viewer.getByRole('timer')).toContainText(/0:0?\d|0:10/);
    await expect(viewer).toHaveCount(0, { timeout: 15_000 });
    await expect(messages(bobPage).locator('.chat-media-expiry').filter({ hasText: 'Media expired' })).toBeVisible();
    captions.endStep('View-once media becomes Viewed. Timed media counts down and disappears.');

    await page.getByRole('button', { name: 'Chat info' }).click();
    await page.getByRole('region', { name: /^Chat info for / }).waitFor();
    await page.getByRole('button', { name: 'Clear chat' }).click();
    await page.getByRole('dialog', { name: 'Clear chat' }).getByRole('button', { name: 'Clear for everyone' }).click();
    await expect(messages(page).locator('.chat-message-row')).toHaveCount(0);
    // For everyone: Bob's copy goes too (docs/specs/chat-clear.md).
    await expect(row(bobPage, 'Meet by the red gate')).toHaveCount(0, { timeout: 30_000 });
    for (const packet of packets) {
      for (const marker of ['Meet by the red gate', 'I will bring tools', 'secret-snapshot.jpg', 'Secret disappearing caption', 'open_media', '❤️']) {
        expect(packet.includes(Buffer.from(marker)), marker).toBe(false);
      }
    }
    await captions.save();
  } finally {
    await Promise.all([remote.close(), third.close()]);
  }
});

test('deleting queued or failed sends prevents later delivery', async ({ page, browser }, info) => {
  test.setTimeout(150_000);
  const captions = proofCaptions(info);
  const alice = account('cancelalice');
  const bob = account('cancelbob');
  const other = await browser.newContext();
  try {
    const bobPage = await other.newPage();
    await signUp(page, alice);
    await signUp(bobPage, bob);
    for (const person of [alice, bob]) {
      await entitle(person);
    }
    await connect(page, bobPage, alice, bob);
    const open = async (target: Page, name: string) => {
      await target.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) }).first().click();
      await messages(target).waitFor();
    };
    const send = async (text: string) => {
      await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
      await page.getByRole('button', { name: 'Send', exact: true }).click();
    };
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(bob.username) }).click();
    await messages(page).waitFor();

    const sendRequest = /\/chats\/[^/]+\/messages(?:\?.*)?$/;
    const queued = 'Cancel before the worker starts this send';
    let markBlocked!: () => void;
    let release!: () => void;
    const blocked = new Promise<void>((resolve) => { markBlocked = resolve; });
    const gate = new Promise<void>((resolve) => { release = resolve; });
    let held = false;
    await page.context().route(sendRequest, async (route) => {
      if (!held && route.request().method() === 'GET') {
        held = true;
        markBlocked();
        await gate;
      }
      await route.continue();
    });
    try {
      await blocked;
      await send(queued);
      const sending = messages(page).locator('.chat-message-row').filter({ hasText: queued });
      await expect(sending.getByText('Sending…', { exact: true })).toBeVisible();
      await sending.locator('.bubble').click({ button: 'right' });
      await page.getByRole('button', { name: 'Delete', exact: true }).click();
      await page.getByRole('button', { name: 'Delete unsent message' }).click();
      release();
      await expect(sending).toHaveCount(0);
      captions.endStep('Deleting a message while its send is queued prevents the core from submitting it.');
    } finally {
      release();
      await page.context().unroute(sendRequest);
    }
    let attempted = 0;
    await page.context().route(sendRequest, async (route) => {
      if (route.request().method() === 'POST') {
        attempted++;
        await route.abort('internetdisconnected');
      } else await route.continue();
    });
    const text = 'Do not deliver this queued message';
    await send(text);
    const draft = messages(page).locator('.chat-message-row').filter({ hasText: text });
    await expect(draft.getByText('Not sent', { exact: false })).toBeVisible();
    expect(attempted).toBeGreaterThan(0);
    await draft.click({ button: 'right' });
    await page.getByRole('button', { name: 'Delete', exact: true }).click();
    await page.getByRole('button', { name: 'Delete unsent message' }).click();
    await expect(draft).toHaveCount(0);

    await page.context().unroute(sendRequest);
    await page.reload();
    // On a phone the chat itself reopens and covers the list.
    if (page.viewportSize()!.width >= 720) await open(page, bob.username);
    else await messages(page).waitFor();
    await send('This subsequent message should arrive');
    await bobPage.goto('/#chats');
    await open(bobPage, alice.username);
    await expect(messages(bobPage).getByText('This subsequent message should arrive')).toBeVisible();
    await expect(messages(bobPage).getByText(text)).toHaveCount(0);
    await expect(messages(bobPage).getByText(queued)).toHaveCount(0);
    captions.endStep('After reconnect and reload, only the subsequent message reaches the recipient.');
  } finally {
    await captions.save();
    await other.close();
  }
});
