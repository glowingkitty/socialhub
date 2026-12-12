import type { Locator } from '@playwright/test';

export async function openPostAttachmentChooser(composer: Locator) {
  await composer.getByRole('button', { name: 'More', exact: true }).click();
  await composer.getByRole('menu', { name: 'More', exact: true })
    .getByRole('menuitem', { name: 'Add photos, video or documents', exact: true }).click();
}
