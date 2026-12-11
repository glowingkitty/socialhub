/**
 * Settings → Privacy for message requests and People (docs/specs/message-requests.md):
 * - "Allow message requests from people you haven't met" (on by default). Off: your Message
 *   button is hidden for them and the server refuses their requests.
 * - "Hide me from People discovery" (off by default): your public profile stays reachable by
 *   link but isn't listed in People.
 * - Declined message requests, with Undo. Declining is silent: they still see "Request sent".
 * Native: MessageRequestSettingsView.swift.
 */
import { useEffect, useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { demo } from "#lib/demo";
import { demoDeclinedMessageRequests, restoreDemoMessageRequest } from "#lib/demo-message-requests";
import { social, type MessageRequest } from "#lib/social";
import { useStore } from "#lib/store";
import type { DiscoverySettings } from "#lib/backend/types";
import "./MessageRequestSettings.css";
import { t } from "#lib/i18n";

export default function MessageRequestSettings() {
  useStore();
  const api = backend();
  const live = REAL_BACKEND && !!api.discovery && !!api.invites?.available();
  const [settings, setSettings] = useState<DiscoverySettings | null>(REAL_BACKEND ? null : { listed: true, message_requests: true });
  const [rows, setRows] = useState<MessageRequest[] | null>(null);
  const [status, setStatus] = useState("");
  useEffect(() => {
    if (!live) return;
    let active = true;
    api.discovery!.get().then((value) => active && setSettings(value), (error) => active && setStatus(friendlyError(error, t("requests.settingsLoadFailed"))));
    return () => { active = false; };
  }, [live]);
  useEffect(() => {
    if (!live || !api.messageRequests) return;
    let active = true;
    api.messageRequests.declined().then((list) => active && setRows(list), (error) => active && setStatus(friendlyError(error, t("requests.declinedLoadFailed"))));
    return () => { active = false; };
  }, [live, social.messageIncoming.length]);
  if (REAL_BACKEND && !live) return null;
  void demo.messageRequestsDone;
  const declined = REAL_BACKEND ? rows : demoDeclinedMessageRequests();

  async function change(next: Partial<DiscoverySettings>) {
    setStatus("");
    const before = settings;
    setSettings((current) => current && { ...current, ...next });
    try {
      if (api.discovery) setSettings(await api.discovery.set(next));
      setStatus(t("requests.saved"));
    } catch (error) {
      setSettings(before);
      setStatus(friendlyError(error, t("requests.settingSaveFailed")));
    }
  }
  async function undo(request: MessageRequest) {
    setStatus("");
    try {
      if (api.messageRequests) await api.messageRequests.restore(request.id);
      else restoreDemoMessageRequest(request.id);
      setRows((current) => current?.filter((row) => row.id !== request.id) ?? null);
      setStatus(t("requests.restored", { name: request.name }));
    } catch (error) {
      setStatus(friendlyError(error, t("requests.undoFailed")));
    }
  }
  return (
    <div className="message-request-settings" role="group" aria-labelledby="message-request-settings-title" data-component="MessageRequestSettings">
      <h3 id="message-request-settings-title">{t("requests.mrTitle")}</h3>
      <label className="toggle-row">
        <input type="checkbox" checked={settings?.message_requests ?? true} disabled={!settings}
          onChange={(event) => void change({ message_requests: event.currentTarget.checked })} data-testid="allow-message-requests" />
        <span>{t("requests.mrAllow")}</span>
      </label>
      <p className="note">{t("requests.mrAllowNote")}</p>
      <label className="toggle-row">
        <input type="checkbox" checked={settings ? !settings.listed : false} disabled={!settings}
          onChange={(event) => void change({ listed: !event.currentTarget.checked })} data-testid="hide-from-people" />
        <span>{t("requests.mrHide")}</span>
      </label>
      <p className="note">{t("requests.mrHideNote")}</p>
      <h4>{t("requests.declinedTitle")}</h4>
      <p className="note">{t("requests.declinedNote")}</p>
      {declined === null ? (
        <p className="note" role="status">{t("common.loading")}</p>
      ) : declined.length ? (
        <ul data-testid="declined-message-requests">
          {declined.map((request) => (
            <li key={request.id}>
              <img src={request.avatar} alt="" />
              <span className="name">{request.name}</span>
              <button type="button" className="button outline" onClick={() => void undo(request)} aria-label={t("requests.a11yUndoDecline", { name: request.name })}>{t("requests.undo")}</button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="note">{t("requests.declinedEmpty")}</p>
      )}
      <p className="status" role="status">{status}</p>
    </div>
  );
}
