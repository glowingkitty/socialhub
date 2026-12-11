export default async function (page, { checkpoint, caption }) {
  await page.getByRole("button", { name: "Connect Discord channel" }).click();
  await page.getByLabel("Discord webhook URL").fill("https://discord.com/api/webhooks/123456789/synthetic-webhook");
  await page.getByRole("button", { name: "Connect", exact: true }).click();
  await page.getByRole("checkbox", { name: /Announcements.*Discord/ }).waitFor();
  caption("Connect a managed Discord channel with a webhook.");
  await page.getByRole("button", { name: "Connect Telegram channel" }).click();
  await page.getByLabel("Telegram bot token").fill("123456789:synthetic_bot_token");
  await page.getByLabel("Telegram channel").fill("@market_news");
  await page.getByRole("button", { name: "Connect", exact: true }).click();
  await page.getByRole("checkbox", { name: /@market_news.*Telegram/ }).waitFor();
  caption("Connect a Telegram channel with a bot and channel name.");
  await checkpoint("managed-channels");
}
