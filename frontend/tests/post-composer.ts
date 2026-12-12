import type { Locator } from '@playwright/test';

export async function openPostAttachmentChooser(composer: Locator) {
  await composer.getByRole('button', { name: 'Add', exact: true }).click();
  await composer.getByRole('button', { name: 'Add photos, video or documents', exact: true }).click();
}
