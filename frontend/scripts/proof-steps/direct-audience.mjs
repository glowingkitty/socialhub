export default async function (page, { checkpoint, caption }) {
  const audience = page.getByRole("dialog", { name: "Choose audience" });
  await audience.getByRole("checkbox", { name: /Announcements.*Discord/ }).check();
  await audience.getByRole("checkbox", { name: /@market_news.*Telegram/ }).check();
  caption("Select Discord and Telegram destinations under the public audience.");
  await checkpoint("selected");
}
