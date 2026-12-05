/**
 * The top of a group chat's history (owner correction, 5 Dec 2026; docs/specs/group-invite-links.md):
 * for admins an "Invite people" entry (the invite link with copy, share and QR code) and the people
 * asking to join through the link, with Accept and Decline ("Approve each person who joins" is
 * the default). Names arrive end-to-end encrypted. A full group says "Group is full (20/20)".
 * Apple: `GroupChatTop.swift`.
 */
import { useState } from "react";
import { friendlyError } from "#lib/backend/errors";
import { GROUP_MEMBER_MAX, groupFullText } from "#lib/group-chats";
import type { GroupJoinRequest } from "#lib/group-invite";
import "./GroupChatTop.css";

interface Props {
  /** Members, you included. */
  members: number;
  requests: GroupJoinRequest[];
  onInvite: () => void;
  onAccept: (id: string) => Promise<void>;
  onDecline: (id: string) => Promise<void>;
}

export default function GroupChatTop({ members, requests, onInvite, onAccept, onDecline }: Props) {
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const full = members >= GROUP_MEMBER_MAX;
  async function run(id: string, action: () => Promise<void>) {
    if (busy) return;
    setBusy(id);
    setError("");
    try {
      await action();
    } catch (failure) {
      setError(friendlyError(failure, "That didn’t work. Try again."));
    } finally {
      setBusy("");
    }
  }
  return (
    <div className="gct" data-component="GroupChatTop">
      <button type="button" className="gct-invite" onClick={onInvite} data-component="GroupChatTop">
        <span className="gct-icon" aria-hidden="true" data-component="GroupChatTop">
          <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c.7-3.6 3.3-5.6 6.5-5.6s5.8 2 6.5 5.6M19 8v6M16 11h6" /></svg>
        </span>
        <span className="gct-text" data-component="GroupChatTop">
          <strong data-component="GroupChatTop">Invite people</strong>
          <small data-component="GroupChatTop">{full ? groupFullText(members) : `Share a link or QR code · ${members}/${GROUP_MEMBER_MAX} members`}</small>
        </span>
        <span className="gct-chevron" aria-hidden="true" data-component="GroupChatTop">›</span>
      </button>
      {requests.length ? (
        <ul className="gct-requests" aria-label="Asking to join" data-component="GroupChatTop">
          {requests.map((request) => (
            <li key={request.id} className="gct-request" data-component="GroupChatTop">
              <p data-component="GroupChatTop">
                <strong data-component="GroupChatTop">{request.name}</strong> wants to join via invite link
                {request.guest ? <small data-component="GroupChatTop"> · no account yet</small> : null}
              </p>
              {full ? <p className="gct-full" data-component="GroupChatTop">{groupFullText(members)}. They’re added when there’s room.</p> : null}
              <div className="gct-actions" data-component="GroupChatTop">
                <button type="button" className="button outline" disabled={!!busy} onClick={() => void run(request.id, () => onDecline(request.id))}
                  aria-label={`Decline ${request.name}`} data-component="GroupChatTop">Decline</button>
                <button type="button" className="button primary" disabled={!!busy || full || request.approved} onClick={() => void run(request.id, () => onAccept(request.id))}
                  aria-label={`Accept ${request.name}`} data-component="GroupChatTop">{busy === request.id ? "Adding…" : request.approved ? "Accepted" : "Accept"}</button>
              </div>
            </li>
          ))}
        </ul>
      ) : null}
      {error ? <p className="error" role="alert" data-component="GroupChatTop">{error}</p> : null}
    </div>
  );
}
