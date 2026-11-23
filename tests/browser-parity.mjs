// Browser acceptance driver. Credentials arrive only over the parent's stdin.
import assert from 'node:assert/strict';
import { createInterface } from 'node:readline';
import { chromium, firefox, webkit, expect } from '../frontend/node_modules/@playwright/test/index.mjs';

const channel = createInterface({ input: process.stdin });
const lines = channel[Symbol.asyncIterator]();
const receive = async () => JSON.parse((await lines.next()).value);
const fixture = await receive();
const watchdog = setTimeout(() => {
  console.error('Browser acceptance exceeded its three minute deadline');
  process.exit(1);
}, 180_000);
const browser = await ({ chromium, firefox, webkit })[fixture.browser ?? 'chromium'].launch({ headless: true });
const page = await browser.newPage();
page.setDefaultTimeout(25_000);
page.setDefaultNavigationTimeout(25_000);

// The parent reads emailed codes from the development mailbox.
async function codeFor(verificationId) {
  process.stdout.write(JSON.stringify({ command: 'email_code:' + verificationId }) + '\n');
  return (await receive()).code;
}
// Password login on a new browser client (window[name]): email code first.
async function sdkLogin(name, f) {
  const id = await page.evaluate(async ([n, email]) => (await window[n].requestCode(email)).verification_id, [name, f.email]);
  const code = await codeFor(id);
  await page.evaluate(async ([n, email, password, id, code]) => { await window[n].login(email, password, id, code); }, [name, f.email, f.password, id, code]);
}
async function loginUi() {
  await page.locator('#login [name=email]').fill(fixture.email);
  await page.locator('#login-code').click();
  await expect(page.locator('#login [name=verification_id]')).not.toHaveValue('');
  const code = await codeFor(await page.locator('#login [name=verification_id]').inputValue());
  await page.locator('#login [name=code]').fill(code);
  await page.locator('#login [name=password]').fill(fixture.password);
  await page.locator('#login button[type=submit]').click();
  await page.locator('#workspace').waitFor({ state: 'visible' });
}

try {
  let result = {};
  if (fixture.mode === 'wasm') {
    await page.goto(fixture.base);
    await page.evaluate(async f => {
      const { Client } = await import('/client.js');
      window.sdk = new Client();
      sdk.adapter = f.adapter;
    }, fixture);
    await sdkLogin('sdk', fixture);
    assert.equal((await page.evaluate(() => sdk.contacts()))[0].data.name, 'browser restored contact');
    assert.equal((await page.evaluate(async id => sdk.readPost(await sdk.call('GET', '/posts/' + id)), fixture.post)).body.text, 'encrypted native to browser post');
    // The native owner claims the browser's real uploaded MLS key package only
    // after login has published it, then sends a real native encrypted message.
    process.stdout.write(JSON.stringify({ command: 'ready_for_chat' }) + '\n');
    fixture.chat = (await receive()).chat;
    assert.equal((await page.evaluate(id => sdk.syncChat(id), fixture.chat)).live_state, 'ready');
    assert.deepEqual((await page.evaluate(id => sdk.history(id), fixture.chat)).map(m => m.body.text), ['native Rust to browser WASM']);
    await page.evaluate(id => sdk.sendChat(id, 'browser WASM to native Rust'), fixture.chat);
    const reply = await page.evaluate(id => sdk.post('encrypted browser reply', 'met', id), fixture.post);
    if (fixture.browser === 'chromium') {
      const cdp = await page.context().newCDPSession(page);
      await cdp.send('WebAuthn.enable');
      await cdp.send('WebAuthn.addVirtualAuthenticator', { options: {
        protocol: 'ctap2', ctap2Version: 'ctap2_1', transport: 'internal',
        hasResidentKey: true, hasUserVerification: true, isUserVerified: true,
        automaticPresenceSimulation: true, hasPrf: true,
      } });
      const enrolled = await page.evaluate(() => sdk.enrollPasskey());
      assert.equal(enrolled.enrolled, true);
      const preservesMaster = await page.evaluate(async email => {
        const { Client } = await import('/client.js');
        const master = sdk.master;
        window.fresh = new Client();
        await fresh.passkeyLogin(email);
        const contacts = await fresh.contacts();
        return fresh.master === master && contacts[0].data.name === 'browser restored contact';
      }, fixture.email);
      assert.equal(preservesMaster, true);
      await page.reload();
      await page.evaluate(async email => {
        const { Client } = await import('/client.js');
        window.sdk = new Client();
        await sdk.passkeyLogin(email);
      }, fixture.email);
      result.prf = true;
    } else {
      await page.reload();
      await page.evaluate(async () => {
        const { Client } = await import('/client.js');
        window.sdk = new Client();
      });
      await sdkLogin('sdk', fixture);
    }
    assert.equal((await page.evaluate(id => sdk.history(id), fixture.chat)).length, 2);
    await page.evaluate(id => sdk.sendChat(id, 'after browser restart'), fixture.chat);
    result.reply_id = reply.id;
    result.adapter = await page.evaluate(() => sdk.adapter);
  } else if (fixture.mode === 'minimal-ui') {
    await page.goto(fixture.base);
    await loginUi();
    await page.locator('#contact [name=name]').fill('Private UI contact');
    await page.locator('#contact [name=phone]').fill('+49123456');
    await page.locator('#contact button').click();
    await expect(page.locator('#status')).toHaveText('Signed in as alice');
    await page.locator('[data-action=contacts]').click();
    await expect(page.locator('#results')).toContainText('Private UI contact');
    result.saved = true;
  } else if (fixture.mode === 'stale-writer') {
    await page.goto(fixture.base);
    await page.evaluate(async () => {
      const { Client } = await import('/client.js');
      window.first = new Client();
      window.second = new Client();
    });
    await sdkLogin('first', fixture);
    await sdkLogin('second', fixture);
    // Counting fetch calls proves that the stale journal fails before publication.
    const blocked = await page.evaluate(async () => {
      const original = window.fetch;
      let network = 0;
      window.fetch = (...args) => { network++; return original(...args); };
      let error;
      try { await first.save(); } catch (failure) { error = failure.message; }
      window.fetch = original;
      await first.load();
      await first.save();
      return { error, network };
    });
    assert.deepEqual(blocked, { error: 'journal_changed_reload_before_retry', network: 0 });
    result.blocked = true;
  } else if (fixture.mode === 'pairing') {
    await page.goto(fixture.base + '/#' + new URLSearchParams(fixture.fields));
    await loginUi();
    await page.locator('#pairing').waitFor({ state: 'visible' });
    await expect(page.locator('#pair-code')).toHaveText(fixture.code);
    const pending = await page.evaluate(async f => {
      const response = await fetch('/pairing/' + f.fields.pair_id, { headers: { 'X-Pair-Token': f.poll_token } });
      return response.json();
    }, fixture);
    assert.deepEqual(pending, { state: 'pending' });
    await page.locator('#approve-pair').click();
    await expect(page.locator('#pairing')).toBeHidden();
    await expect(page.locator('#status')).toHaveText('Signed in as alice');
    result.approved = true;
  } else {
    throw new Error('Unknown browser acceptance case');
  }
  process.stdout.write(JSON.stringify({ result }) + '\n');
} catch (error) {
  // Do not print fixture data, page state, credentials, or decrypted contact data.
  console.error(`${fixture.mode}/${fixture.browser ?? 'chromium'}/${fixture.adapter ?? ''}: ${error.stack}`);
  process.exitCode = 1;
} finally {
  await browser.close();
  channel.close();
  clearTimeout(watchdog);
}
