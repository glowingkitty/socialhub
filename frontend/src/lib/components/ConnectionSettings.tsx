/**
 * Settings for connection requests (docs/specs/invite-links.md):
 * - Email notifications: a new request is emailed only when no SocialHub app is installed on
 *   your devices (pushes can't be relied on then). The email never names the person.
 * - Rejected requests: rejecting is silent (they still see "pending"); review or undo it here.
 * The Apple app mirrors these in `ConnectionSettingsView.swift`.
 */
import { useEffect, useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { social, type PendingRequest } from "#lib/social";
import { demoRejected } from "#lib/demo-requests";
import { useStore } from "#lib/store";
import { demo, personById } from "#lib/demo";
import { blocks, unblockPerson } from "#lib/blocks";
import type { EmailSettings } from "#lib/backend/types";
import "./ConnectionSettings.css";
import { t } from "#lib/i18n";

export function EmailNotificationSettings() {
  const invites = backend().invites;
  const [settings, setSettings] = useState<EmailSettings | null>(null);
  const [status, setStatus] = useState("");
  useEffect(() => {
    if (!invites?.available()) return;
    let active = true;
    invites.email().then((value) => active && setSettings(value), (error) => active && setStatus(friendlyError(error, t("requests.emailLoadFailed"))));
    return () => { active = false; };
  }, []);
  if (!invites?.available()) return null;
  async function toggle(on: boolean) {
    setStatus("");
    try {
      setSettings(await invites!.setEmail(on));
      setStatus(t("requests.saved"));
    } catch (error) {
      setStatus(friendlyError(error, t("requests.emailSaveFailed")));
    }
  }
  return (
    <div className="connection-settings email-settings" role="group" aria-labelledby="email-settings-title" data-component="ConnectionSettings">
      <h3 id="email-settings-title" data-component="ConnectionSettings">{t("requests.emailTitle")}</h3>
      <label className="toggle-row" data-component="ConnectionSettings">
        <input type="checkbox" checked={settings?.connectionRequests ?? true} disabled={!settings}
          onChange={(event) => void toggle(event.currentTarget.checked)} data-component="ConnectionSettings" />
        <span data-component="ConnectionSettings">{t("requests.emailNewRequests")}</span>
      </label>
      <p className="note" data-component="ConnectionSettings">
        {settings?.nativeApp
          ? t("requests.emailNativeApp")
          : t("requests.emailNote")}
      </p>
      <p className="status" role="status" data-component="ConnectionSettings">{status}</p>
    </div>
  );
}

export function RejectedRequests() {
  useStore();
  const invites = backend().invites;
  const [rows, setRows] = useState<PendingRequest[] | null>(null);
  const [status, setStatus] = useState("");
  const available = !!invites && (REAL_BACKEND ? invites.available() : true);
  const load = () => invites?.rejected().then(setRows, (error) => setStatus(friendlyError(error, t("requests.rejectedLoadFailed"))));
  // Demo: follows the fixture list; accounts load from the server.
  const demoRows = REAL_BACKEND ? null : demoRejected();
  useEffect(() => {
    if (available && REAL_BACKEND) void load();
  }, [available, social.incoming.length]);
  if (!available) return null;
  const list = demoRows ?? rows;
  async function undo(request: PendingRequest) {
    setStatus("");
    try {
      await invites!.restore(request.id);
      setRows((current) => current?.filter((row) => row.id !== request.id) ?? null);
      setStatus(t("requests.restored", { name: request.name }));
    } catch (error) {
      setStatus(friendlyError(error, t("requests.undoFailed")));
    }
  }
  void demo.dismissedMeetingRequests.length;
  return (
    <div className="connection-settings rejected-requests" role="group" aria-labelledby="rejected-title" data-component="ConnectionSettings">
      <h3 id="rejected-title" data-component="ConnectionSettings">{t("requests.rejectedTitle")}</h3>
      <p className="note" data-component="ConnectionSettings">{t("requests.rejectedNote")}</p>
      {list === null ? (
        <p className="note" role="status" data-component="ConnectionSettings">{t("common.loading")}</p>
      ) : list.length ? (
        <ul data-component="ConnectionSettings">
          {list.map((request) => (
            <li key={request.id} data-component="ConnectionSettings">
              <img src={request.avatar} alt="" data-component="ConnectionSettings" />
              <span className="name" data-component="ConnectionSettings">{request.name}</span>
              <button type="button" className="button outline" onClick={() => void undo(request)} aria-label={t("requests.a11yUndoReject", { name: request.name })} data-component="ConnectionSettings">{t("requests.undo")}</button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="note" data-component="ConnectionSettings">{t("requests.rejectedEmpty")}</p>
      )}
      <p className="status" role="status" data-component="ConnectionSettings">{status}</p>
    </div>
  );
}

/**
 * Settings → Privacy and security → Blocked people (owner, 5 Dec 2026): everyone you blocked (from
 * a chat's info page, a report or a message request), with Unblock. They were never told, and
 * unblocking doesn't reconnect you (a new "We've met" is needed). Apple: `BlockedPeopleView`.
 */
export function BlockedPeople() {
  useStore();
  const [status, setStatus] = useState("");
  async function unblock(id: string, name: string) {
    setStatus("");
    try {
      await unblockPerson(id);
      setStatus(t("requests.unblocked", { name }));
    } catch (error) {
      setStatus(friendlyError(error, t("requests.unblockFailed")));
    }
  }
  return (
    <div className="connection-settings blocked-people" role="group" aria-labelledby="blocked-title" data-component="ConnectionSettings">
      <h3 id="blocked-title" data-component="ConnectionSettings">{t("requests.blockedTitle")}</h3>
      <p className="note" data-component="ConnectionSettings">{t("requests.blockedNote")}</p>
      {blocks.ids.length ? (
        <ul data-component="ConnectionSettings">
          {blocks.ids.map((id) => {
            const person = personById(id);
            const name = person?.name || t("requests.someoneUnknown");
            return (
              <li key={id} data-component="ConnectionSettings">
                <img src={person?.avatar} alt="" data-component="ConnectionSettings" />
                <span className="name" data-component="ConnectionSettings">{name}</span>
                <button type="button" className="button outline" onClick={() => void unblock(id, name)} aria-label={t("requests.a11yUnblock", { name })} data-component="ConnectionSettings">{t("requests.unblock")}</button>
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="note" data-component="ConnectionSettings">{t("requests.blockedEmpty")}</p>
      )}
      <p className="status" role="status" data-component="ConnectionSettings">{status}</p>
    </div>
  );
}
