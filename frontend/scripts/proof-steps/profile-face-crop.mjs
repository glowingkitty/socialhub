export default async function (page, { caption, checkpoint }) {
  const url = new URL('/dev/preview/ProfileImagePicker?chrome=0&variant=faceCrop', page.url());
  await page.goto(url.href);
  const zoom = page.getByRole('slider', { name: 'Crop your private photo zoom' });
  await zoom.waitFor();
  if (await zoom.inputValue() !== '160') throw new Error('Expected the suggested crop');
  caption('The crop preview starts at the suggested zoom.');
  await checkpoint('suggested');
  await zoom.focus();
  await zoom.press('ArrowRight');
  if (await zoom.inputValue() === '160') throw new Error('Expected the crop to be adjustable');
  caption('The crop can still be adjusted before saving.');
  await page.getByRole('button', { name: 'Use this photo' }).click();
}
