/**
 * Chat reminders (browser-local): checked every second. A due reminder shows a browser
 * notification when the user granted permission, else an in-app toast with "Open".
 */
import { demo, notify, saveDemo } from "./demo";
import { dueReminders } from "./chat-actions";
import { openPanel } from "./panels";

let started = false;
export function startChatReminders(open: (chatId: string) => void = (id) => openPanel({ kind: "chat", id })) {
  if (started || typeof window === "undefined") return;
  started = true;
  window.setInterval(() => {
    const due = dueReminders(demo.conversations, new Date());
    if (!due.length) return;
    for (const chat of due) {
      chat.reminder = null;
      const body = chat.messages.at(-1)?.text ?? "Time to follow up.";
      const title = `Reminder: ${chat.title}`;
      if (typeof Notification !== "undefined" && Notification.permission === "granted") {
        const shown = new Notification(title, { body, tag: `chat-reminder-${chat.id}` });
        shown.onclick = () => {
          window.focus();
          open(chat.id);
        };
      } else notify(title, { label: "Open", run: () => open(chat.id) });
    }
    saveDemo();
  }, 1000);
}

/** Ask for notification permission once, when the first reminder is set. */
export function askNotificationPermission() {
  if (typeof Notification !== "undefined" && Notification.permission === "default") void Notification.requestPermission().catch(() => {});
}
