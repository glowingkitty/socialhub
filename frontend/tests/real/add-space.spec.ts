import { expect, test } from '@playwright/test';
import { account, cliDevice, signUp } from './backend';
import { proofCaptions } from './proof';

test('Add space saves the new space to the signed-in account after a reload', async ({ page }, info) => {
  const caption = proofCaptions(info);
  const owner = account('newspace');
  await signUp(page, owner);
  const cli = cliDevice();
  await cli.login(owner.email);
  cli.run(['development-entitlement']);
  await page.goto('/#spaces');
  await expect(page.locator('.add-fab')).toBeVisible();
  caption.begin();
  const title = `Workshop ${owner.username}`;
  await page.locator('.add-fab').click();
  const form = page.getByRole('dialog', { name: 'Add space' });
  await expect(form).not.toContainText('browser demo');
  await form.getByRole('textbox', { name: 'Space name' }).fill(title);
  await form.getByRole('searchbox', { name: 'Location', exact: true }).fill('Workshop Lane 19');
  await form.getByRole('textbox', { name: 'City', exact: true }).fill('Berlin');
  if (process.env.SOCIALHUB_EXPORT_PROOF === '1') await page.screenshot({ path: info.outputPath('add-space-form.png') });
  caption.endStep('Enter the new space while signed in.');
  const saved = page.waitForResponse((response) =>
    new URL(response.url()).pathname.endsWith('/spaces') && response.request().method() === 'POST');
  await form.getByRole('button', { name: 'Add space', exact: true }).click();
  expect((await saved).ok()).toBe(true);
  await expect(form).toBeHidden();
  const spaces = cli.run(['spaces', '--city', 'Berlin']) as { title: string; saved: boolean; address: string }[];
  expect(spaces).toContainEqual(expect.objectContaining({ title, saved: true, address: 'Workshop Lane 19' }));
  await page.reload();
  const entry = page.getByRole('button', { name: `View ${title}` });
  await expect(entry).toBeVisible();
  await entry.click();
  await expect(page.getByRole('button', { name: 'Saved', exact: true }).filter({ visible: true }).last()).toHaveAttribute('aria-pressed', 'true');
  if (process.env.SOCIALHUB_EXPORT_PROOF === '1') await page.screenshot({ path: info.outputPath('added-space-saved.png') });
  caption.endStep('Reload and open the new space. It is already saved.');
  await caption.save();
});
