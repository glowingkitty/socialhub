import { t } from "#lib/i18n";
import { useEffect, useSyncExternalStore } from "react";
import { demo } from "#lib/demo";
import type { Message } from "#lib/types";
import "./ChatPhotoProtection.css";

const setting = "socialhub-block-stranger-nudes";
const listeners = new Set<() => void>();
let enabled = true;
try { enabled = localStorage.getItem(setting) !== "off"; } catch { /* Defaults on. */ }
const revealed = new Set<string>();
type Verdict = "clear" | "sensitive" | "unavailable";
type ProtectionStatus = "checking" | Exclude<Verdict, "clear">;
const verdicts = new Map<string, Verdict>();
const pending = new Set<string>();
let revision = 0;

function changed() {
  revision++;
  for (const listener of listeners) listener();
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function useStrangerPhotoSetting() {
  useSyncExternalStore(subscribe, () => revision, () => 0);
  return enabled;
}

export function isStrangerPhoto(message: Message, index: number) {
  return message.media?.[index]?.kind === "image" && message.authorId !== "me"
    && !demo.people.some((person) => person.id === message.authorId && person.connected);
}

export function ChatPhotoProtectionSetting() {
  const block = useStrangerPhotoSetting();
  return <div className="reminder-settings">
    <label className="call-relay-toggle">
      <input type="checkbox" role="switch" checked={block} onChange={(event) => {
        enabled = event.currentTarget.checked;
        try { localStorage.setItem(setting, enabled ? "on" : "off"); } catch { /* Session setting still applies. */ }
        changed();
      }} />
      <span>{t("chats.blockStrangerNudity")}</span>
    </label>
    <p className="note">{t("chats.strangerPhotoNote")}</p>
  </div>;
}

export function useChatPhotoProtection(chatId: string, message: Message, index: number, source?: string) {
  const key = `${chatId}/${message.id}/${index}`;
  const block = useStrangerPhotoSetting() && isStrangerPhoto(message, index) && !revealed.has(key);
  // A clear thumbnail never authorizes a different rendition.
  const scanKey = source ? `${key}/${source}` : undefined;
  const verdict = scanKey ? verdicts.get(scanKey) : undefined;
  useEffect(() => {
    if (!block || !source || !scanKey || verdicts.has(scanKey) || pending.has(scanKey)) return;
    if (!/^blob:|^data:image\//.test(source)) {
      verdicts.set(scanKey, "unavailable");
      changed();
      return;
    }
    pending.add(scanKey);
    void Promise.all([fetch(source).then((response) => response.blob()), import("#lib/private-photo/check")])
      .then(([photo, { moderateChatPhoto }]) => moderateChatPhoto(photo))
      .catch(() => "unavailable" as const)
      .then((result) => {
        verdicts.set(scanKey, result);
        pending.delete(scanKey);
        changed();
      });
  }, [block, scanKey, source]);
  const status: ProtectionStatus | undefined = block && source && verdict !== "clear" ? verdict ?? "checking" : undefined;
  return { status, covered: block && verdict !== "clear", reveal: () => { revealed.add(key); changed(); } };
}

export function ChatPhotoProtectionNotice({ status, reveal }: {
  status: ProtectionStatus;
  reveal: () => void;
}) {
  return <div className="chat-photo-protection">
    {status === "checking" ? <span role="status">{t("chats.photoProtectionChecking")}</span> : <>
      <span>{status === "sensitive" ? t("chats.photoProtectionSensitive") : t("chats.photoProtectionUnavailable")}</span>
      <button type="button" className="button outline" onClick={(event) => {
        event.stopPropagation();
        reveal();
      }}>{t("chats.photoProtectionReveal")}</button>
    </>}
  </div>;
}
