export default async function (page, { checkpoint, caption }) {
  const audience = page.getByRole("dialog", { name: "Choose audience" });
  const primary = audience.getByRole("checkbox", { name: /Ada on Mastodon.*7f3a/ });
  const studio = audience.getByRole("checkbox", { name: /Ada’s studio.*3c2b/ });
  if (!await primary.isChecked()) throw new Error("Missing first account’s selected channel.");
  await studio.check();
  caption("Select channels from both Buffer accounts for a public post.");
  await checkpoint("both-accounts-selected");
}
