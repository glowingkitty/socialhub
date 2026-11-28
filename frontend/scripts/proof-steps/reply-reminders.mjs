// Proof steps for reply reminders (used by proof-capture.mjs): chats waiting for your reply are
// marked (bar + reply arrow, apart from the unread badge), the Unanswered filter, the settings
// delay with its note, and a reply reminder that names the chat, never the message.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with / }).first().waitFor();
  caption("Chats waiting for your reply: a slim bar and a reply arrow (unread stays the badge)");
  await pause(page, 1800);
  await checkpoint?.("waiting-marks");
  const trigger = page.getByRole("button", { name: "Search and filter", exact: true });
  await trigger.click();
  const panel = page.getByRole("dialog", { name: "Filter chats", exact: true });
  await pause(page, 800);
  await panel.getByRole("button", { name: "Unanswered", exact: true }).click();
  caption("New filter option: Unanswered");
  await pause(page, 1000);
  await panel.getByRole("button", { name: "Show results", exact: true }).click();
  await pause(page, 1500);
  await checkpoint?.("unanswered-filter");
  await page.locator(".filtered-hint").getByRole("button", { name: "Clear", exact: true }).click();
  await pause(page, 600);

  await page.locator('button[aria-label="Open settings"]:visible, button[aria-label="Open menu"]:visible').first().click();
  await page.getByRole("dialog", { name: "Settings" }).getByRole("button", { name: "Notifications and reminders", exact: true }).click();
  const settings = page.getByRole("group", { name: "Reply reminders" });
  await settings.waitFor();
  caption("Settings: remind after 2 days by default, other delays, or off");
  await pause(page, 1600);
  await settings.getByLabel("Reply reminders").selectOption({ label: "After 1 hour" });
  await pause(page, 1200);
  await checkpoint?.("settings");
  await page.keyboard.press("Escape");
  await page.locator('button[aria-label="Close settings"]:visible').click().catch(() => {});

  // Christopher's message has waited for more than an hour (demo time travel).
  await page.evaluate(async () => {
    const { demo } = await import(/* @vite-ignore */ String("/src/lib/demo.ts"));
    for (const chat of demo.conversations) chat.replyRemindedFor = chat.waitingStamp;
    const christopher = demo.conversations.find((chat) => chat.id === "christopher");
    christopher.waitingStamp = new Date(Date.now() - 2 * 3600_000).toISOString();
    delete christopher.replyRemindedFor;
  });
  caption("An hour later: the reminder names the chat, never the message");
  await page.getByRole("status").filter({ hasText: "Chat with Christopher is waiting for your reply" }).waitFor();
  await pause(page, 1800);
  await checkpoint?.("reminder");
}
