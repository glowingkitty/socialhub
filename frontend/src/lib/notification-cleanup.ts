// An open, visible chat has no notifications left in the system's list
// (Apple: SocialHubKit NotificationCleanup.swift). Every push notification about a chat
// carries `data.chat` (static/reminder-sw.js).
export async function closeChatNotifications(chat: string) {
  try {
    const registration = await navigator.serviceWorker?.getRegistration();
    for (const notification of (await registration?.getNotifications()) ?? []) {
      if (notification.data?.chat === chat) notification.close();
    }
  } catch {
    // No service worker or no notification support: nothing to close.
  }
}
