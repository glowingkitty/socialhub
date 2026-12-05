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

export function EmailNotificationSettings() {
  const invites = backend().invites;
  const [settings, setSettings] = useState<EmailSettings | null>(null);
  const [status, setStatus] = useState("");
  useEffect(() => {
    if (!invites?.available()) return;
    let active = true;
    invites.email().then((value) => active && setSettings(value), (error) => active && setStatus(friendlyError(error, "Couldn’t load your email settings.")));
    return () => { active = false; };
  }, []);
  if (!invites?.available()) return null;
  async function toggle(on: boolean, kind: "connection" | "message" = "connection") {
    setStatus("");
    try {
      setSettings(kind === "message" ? await invites!.setMessageEmail!(on) : await invites!.setEmail(on));
      setStatus("Saved.");
    } catch (error) {
      setStatus(friendlyError(error, "Couldn’t save the email setting."));
    }
  }
  return (
    <div className="connection-settings email-settings" role="group" aria-labelledby="email-settings-title" data-component="ConnectionSettings">
      <h3 id="email-settings-title" data-component="ConnectionSettings">Email notifications</h3>
      <label className="toggle-row" data-component="ConnectionSettings">
        <input type="checkbox" checked={settings?.connectionRequests ?? true} disabled={!settings}
          onChange={(event) => void toggle(event.currentTarget.checked)} data-component="ConnectionSettings" />
        <span data-component="ConnectionSettings">New connection requests</span>
      </label>
      {invites.setMessageEmail ? (
        <label className="toggle-row" data-component="ConnectionSettings">
          <input type="checkbox" checked={settings?.messageRequests ?? true} disabled={!settings}
            onChange={(event) => void toggle(event.currentTarget.checked, "message")} data-component="ConnectionSettings" />
          <span data-component="ConnectionSettings">New message requests</span>
        </label>
      ) : null}
      <p className="note" data-component="ConnectionSettings">
        {settings?.nativeApp
          ? "The SocialHub app on your iPhone, iPad or Mac notifies you, so no emails are sent."
          : "Sent only while no SocialHub app is installed on your devices. The email says “You have a new connection request” (or message request) and never who it is from."}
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
  const load = () => invites?.rejected().then(setRows, (error) => setStatus(friendlyError(error, "Couldn’t load rejected requests.")));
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
      setStatus(`${request.name} is back in your requests in People.`);
    } catch (error) {
      setStatus(friendlyError(error, "Couldn’t undo that. Try again."));
    }
  }
  void demo.dismissedMeetingRequests.length;
  return (
    <div className="connection-settings rejected-requests" role="group" aria-labelledby="rejected-title" data-component="ConnectionSettings">
      <h3 id="rejected-title" data-component="ConnectionSettings">Rejected requests</h3>
      <p className="note" data-component="ConnectionSettings">They aren’t told. To them, the request still looks pending, and they can’t send another until you undo it.</p>
      {list === null ? (
        <p className="note" role="status" data-component="ConnectionSettings">Loading…</p>
      ) : list.length ? (
        <ul data-component="ConnectionSettings">
          {list.map((request) => (
            <li key={request.id} data-component="ConnectionSettings">
              <img src={request.avatar} alt="" data-component="ConnectionSettings" />
              <span className="name" data-component="ConnectionSettings">{request.name}</span>
              <button type="button" className="button outline" onClick={() => void undo(request)} aria-label={`Undo reject: ${request.name}`} data-component="ConnectionSettings">Undo</button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="note" data-component="ConnectionSettings">No rejected requests.</p>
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
      setStatus(`${name} is unblocked. You aren’t connected again; you can send a new “We’ve met”.`);
    } catch (error) {
      setStatus(friendlyError(error, "Couldn’t unblock them. Try again."));
    }
  }
  return (
    <div className="connection-settings blocked-people" role="group" aria-labelledby="blocked-title" data-component="ConnectionSettings">
      <h3 id="blocked-title" data-component="ConnectionSettings">Blocked people</h3>
      <p className="note" data-component="ConnectionSettings">They can’t message you, call you or send you a request, and they aren’t told that you blocked them.</p>
      {blocks.ids.length ? (
        <ul data-component="ConnectionSettings">
          {blocks.ids.map((id) => {
            const person = personById(id);
            const name = person?.name || "Someone";
            return (
              <li key={id} data-component="ConnectionSettings">
                <img src={person?.avatar} alt="" data-component="ConnectionSettings" />
                <span className="name" data-component="ConnectionSettings">{name}</span>
                <button type="button" className="button outline" onClick={() => void unblock(id, name)} aria-label={`Unblock ${name}`} data-component="ConnectionSettings">Unblock</button>
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="note" data-component="ConnectionSettings">No one is blocked.</p>
      )}
      <p className="status" role="status" data-component="ConnectionSettings">{status}</p>
    </div>
  );
}
