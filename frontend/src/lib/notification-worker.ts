/** Use a single root-scoped worker so PWA installs and Web Push share a registration. */
export async function registerNotificationWorker(): Promise<ServiceWorkerRegistration | null> {
  try {
    await navigator.serviceWorker.register("/reminder-sw.js", { scope: "/", updateViaCache: "none" });
    return await navigator.serviceWorker.ready;
  } catch {
    return null;
  }
}
