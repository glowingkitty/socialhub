export default async function communityChatRow(page, { caption, checkpoint }) {
  const community = page.getByRole('button', { name: /Workshop Collective/ });
  const wood = page.getByRole('button', { name: /Open conversation with Woodworking/ });
  const sewing = page.getByRole('button', { name: /Open conversation with Sewing/ });
  await community.waitFor();
  if (await community.getAttribute('aria-expanded') !== 'false') throw new Error('Community should start collapsed');
  caption('The community appears as a single row.');
  await checkpoint('collapsed');
  await community.click();
  await wood.waitFor();
  await sewing.waitFor();
  caption('Open the row to see its two channels.');
  await checkpoint('expanded');
}
