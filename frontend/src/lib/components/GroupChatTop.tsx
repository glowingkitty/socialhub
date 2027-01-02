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
import { t, tRich, useLanguage } from "#lib/i18n";
import "./GroupChatTop.css";

interface Props {
  /** Members, you included. */
  members: number;
  /** Most members. */
  max?: number;
  requests: GroupJoinRequest[];
  onInvite: () => void;
  onAccept: (id: string) => Promise<void>;
  onDecline: (id: string) => Promise<void>;
}

export default function GroupChatTop({ members, max = GROUP_MEMBER_MAX, requests, onInvite, onAccept, onDecline }: Props) {
  useLanguage();
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const full = members >= max;
  async function run(id: string, action: () => Promise<void>) {
    if (busy) return;
    setBusy(id);
    setError("");
    try {
      await action();
    } catch (failure) {
      setError(friendlyError(failure, t("groups.settingError")));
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
          <strong data-component="GroupChatTop">{t("groups.invitePeople")}</strong>
          <small data-component="GroupChatTop">{full ? groupFullText(members, max) : t("groups.shareLinkMembers", { count: members, max })}</small>
        </span>
        <span className="gct-chevron" aria-hidden="true" data-component="GroupChatTop">›</span>
      </button>
      {requests.length ? (
        <ul className="gct-requests" aria-label={t("groups.a11yAskingToJoin")} data-component="GroupChatTop">
          {requests.map((request) => (
            <li key={request.id} className="gct-request" data-component="GroupChatTop">
              <p data-component="GroupChatTop">
                {tRich("groups.wantsToJoin", { name: request.name, b: (chunks) => <strong data-component="GroupChatTop">{chunks}</strong> })}
                {request.guest ? <small data-component="GroupChatTop">{t("groups.noAccountYet")}</small> : null}
              </p>
              {full ? <p className="gct-full" data-component="GroupChatTop">{t("groups.fullAddedLater", { count: members, max })}</p> : null}
              <div className="gct-actions" data-component="GroupChatTop">
                <button type="button" className="button outline" disabled={!!busy} onClick={() => void run(request.id, () => onDecline(request.id))}
                  aria-label={t("groups.a11yDecline", { name: request.name })} data-component="GroupChatTop">{t("groups.decline")}</button>
                <button type="button" className="button primary" disabled={!!busy || full || request.approved} onClick={() => void run(request.id, () => onAccept(request.id))}
                  aria-label={t("groups.a11yAccept", { name: request.name })} data-component="GroupChatTop">{busy === request.id ? t("groups.adding") : request.approved ? t("groups.accepted") : t("groups.accept")}</button>
              </div>
            </li>
          ))}
        </ul>
      ) : null}
      {error ? <p className="error" role="alert" data-component="GroupChatTop">{error}</p> : null}
    </div>
  );
}
