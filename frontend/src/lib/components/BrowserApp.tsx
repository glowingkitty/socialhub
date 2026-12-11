import { useEffect, useState } from "react";
import { registerNotificationWorker } from "../notification-worker";
import BrowserAppNotice from "./BrowserAppNotice";

interface InstallPromptEvent extends Event {
  prompt(): Promise<unknown>;
}

const current = document.querySelector<HTMLMetaElement>('meta[name="socialhub-build"]')?.content;
// Listen before React mounts so an early Chrome install event can still be used.
let installPrompt: InstallPromptEvent | undefined;
const listeners = new Set<(prompt: InstallPromptEvent | undefined) => void>();
function setInstallPrompt(prompt: InstallPromptEvent | undefined) {
  installPrompt = prompt;
  for (const listener of listeners) listener(prompt);
}

if (current && !location.pathname.startsWith("/dev/")) {
  if ("serviceWorker" in navigator) void registerNotificationWorker();
  window.addEventListener("beforeinstallprompt", (event) => {
    event.preventDefault();
    setInstallPrompt(event as InstallPromptEvent);
  });
  window.addEventListener("appinstalled", () => setInstallPrompt(undefined));
}

export default function BrowserApp() {
  const [prompt, setPrompt] = useState(installPrompt);
  const [available, setAvailable] = useState<string>();
  const [dismissed, setDismissed] = useState<string>();

  useEffect(() => {
    if (!current) return;
    listeners.add(setPrompt);
    setPrompt(installPrompt);
    let request: AbortController | undefined;
    function check() {
      if (document.visibilityState === "hidden" || !navigator.onLine) return;
      // Resume or reconnect can arrive during an earlier probe. Only the newest reply may win.
      request?.abort();
      const controller = new AbortController();
      const timeout = window.setTimeout(() => controller.abort(), 10_000);
      request = controller;
      void fetch("/pwa/version.json", {
        cache: "no-store",
        signal: controller.signal,
      }).then(async (response) => {
        if (!response.ok || !response.headers.get("content-type")?.includes("application/json")) return;
        const { version } = await response.json() as { version?: unknown };
        if (!controller.signal.aborted && typeof version === "string" && /^[a-f0-9]{64}$/.test(version)) {
          setAvailable(version === current ? undefined : version);
        }
      }).catch(() => {
        // A failed check leaves the current page and drafts usable. Check again on resume.
      }).finally(() => {
        window.clearTimeout(timeout);
        if (request === controller) request = undefined;
      });
    }
    const events = ["focus", "online", "pageshow", "vite:preloadError"] as const;
    for (const event of events) window.addEventListener(event, check);
    document.addEventListener("visibilitychange", check);
    const interval = window.setInterval(check, 300_000);
    check();
    return () => {
      listeners.delete(setPrompt);
      request?.abort();
      for (const event of events) window.removeEventListener(event, check);
      document.removeEventListener("visibilitychange", check);
      window.clearInterval(interval);
    };
  }, []);

  const canUpdate = available !== undefined && available !== dismissed;
  const canInstall = prompt && !matchMedia("(display-mode: standalone)").matches;
  if (!canUpdate && !canInstall) return null;
  return (
    <div className="browser-app-notice-position">
      {canUpdate ? (
        <BrowserAppNotice kind="update" onAction={() => location.reload()} onDismiss={() => setDismissed(available)} />
      ) : (
        <BrowserAppNotice kind="install" onAction={() => {
          setInstallPrompt(undefined);
          void prompt?.prompt().catch(() => {});
        }} onDismiss={() => setInstallPrompt(undefined)} />
      )}
    </div>
  );
}
