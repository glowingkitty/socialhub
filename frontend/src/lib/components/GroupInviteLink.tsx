/**
 * "Invite via link" (docs/specs/group-invite-links.md), inside Group info for admins: the link
 * with its QR code, Copy and Share, how long it works and how many people may join, Reset (a new
 * link; the old one stops at once) and Turn off. Apple: `GroupInviteLinkView.swift`.
 */
import { useEffect, useState } from "react";
import QRCode from "qrcode";
import Modal from "#lib/Modal";
import { friendlyError } from "#lib/backend/errors";
import { GROUP_MEMBER_MAX, groupFullText } from "#lib/group-chats";
import { DEFAULT_EXPIRY_DAYS, EXPIRY_CHOICES, MAX_JOIN_CHOICES, expiryText, groupInviteUrl, type GroupInviteLink } from "#lib/group-invite";
import "./GroupInviteLink.css";

export interface InviteLinkActions {
  load(): Promise<GroupInviteLink | null>;
  create(options?: { reset?: boolean; expiresInDays?: number; maxJoins?: number; approval?: boolean }): Promise<GroupInviteLink>;
  update(options: { expiresInDays?: number; maxJoins?: number; approval?: boolean }): Promise<GroupInviteLink>;
  revoke(): Promise<void>;
}
interface Props {
  groupName: string;
  actions: InviteLinkActions;
  /** For previews: start with this link instead of loading one. */
  initial?: GroupInviteLink | null;
  /** "Copied" and similar short notices. */
  onNotice?: (text: string) => void;
  /** Members, you included (for "Group is full (20/20)"). */
  members?: number;
}

/** "Invite people" from the top of a group chat: the same link view in its own dialog. */
export function GroupInviteDialog({ onClose, ...props }: Props & { onClose: () => void }) {
  return (
    <Modal aria-labelledby="group-invite-title" onClose={onClose} className="new-group-dialog group-invite-dialog" data-component="GroupInviteLink">
      <div className="ng-heading" data-component="GroupInviteLink">
        <h2 id="group-invite-title" data-component="GroupInviteLink">Invite people</h2>
        <button type="button" className="ng-close" aria-label="Close invite people" onClick={onClose} data-component="GroupInviteLink">×</button>
      </div>
      <GroupInviteLink {...props} />
    </Modal>
  );
}

/** A row of chips, one chosen (Apple: the same chips in `GroupInviteLinkView.swift`). */
function Choices({ title, items, selected, disabled, pick }: {
  title: string; items: readonly (readonly [number, string])[]; selected: number; disabled: boolean; pick: (value: number) => void;
}) {
  return (
    <div className="gl-choice" data-component="GroupInviteLink">
      <span className="gl-choice-title" data-component="GroupInviteLink">{title}</span>
      <div className="gl-chips" role="radiogroup" aria-label={title} data-component="GroupInviteLink">
        {items.map(([value, label]) => (
          <button key={value} type="button" role="radio" aria-checked={value === selected} disabled={disabled}
            onClick={() => value !== selected && pick(value)} data-component="GroupInviteLink">{label}</button>
        ))}
      </div>
    </div>
  );
}

/** The expiry choice closest to a link's remaining time (30 days for a fresh link). */
function expiryChoice(link: GroupInviteLink | null): number {
  if (!link?.expiresAt) return link ? 0 : DEFAULT_EXPIRY_DAYS;
  const days = (new Date(link.expiresAt).getTime() - Date.now()) / 86_400_000;
  return EXPIRY_CHOICES.filter((c) => c.days).reduce((best, c) => (Math.abs(c.days - days) < Math.abs(best - days) ? c.days : best), DEFAULT_EXPIRY_DAYS);
}

export default function GroupInviteLink({ groupName, actions, initial, onNotice, members }: Props) {
  const [link, setLink] = useState<GroupInviteLink | null>(initial ?? null);
  const [loading, setLoading] = useState(initial === undefined);
  const [qr, setQr] = useState("");
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const [confirm, setConfirm] = useState<"" | "reset" | "revoke">("");
  const url = link ? groupInviteUrl(link) : "";

  useEffect(() => {
    if (initial !== undefined) return;
    let live = true;
    actions.load()
      .then((found) => (found ? found : actions.create()))
      .then((value) => live && setLink(value))
      .catch((failure) => live && setError(friendlyError(failure, "The invite link couldn’t be loaded. Try again.")))
      .finally(() => live && setLoading(false));
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (!url) return setQr("");
    let live = true;
    void QRCode.toDataURL(url, { errorCorrectionLevel: "M", margin: 1, width: 360 }).then((image) => live && setQr(image)).catch(() => live && setQr(""));
    return () => { live = false; };
  }, [url]);

  async function run(label: string, action: () => Promise<GroupInviteLink | null>, fallback: string) {
    if (busy) return;
    setBusy(label);
    setError("");
    try {
      setLink(await action());
      setConfirm("");
    } catch (failure) {
      setError(friendlyError(failure, fallback));
    } finally {
      setBusy("");
    }
  }
  async function copy() {
    try {
      await navigator.clipboard.writeText(url);
      onNotice?.("Invite link copied");
    } catch {
      setError("Couldn’t copy. Select the link and copy it.");
    }
  }
  async function share() {
    if (navigator.share) {
      try {
        await navigator.share({ title: groupName, text: `Join “${groupName}” on SocialHub`, url });
      } catch {
      }
    } else await copy();
  }

  if (loading) return <p className="gl-status" role="status" data-component="GroupInviteLink">Preparing the invite link…</p>;
  if (!link) {
    return (
      <div className="gl" data-component="GroupInviteLink">
        <p data-component="GroupInviteLink">The invite link is off. Anyone with a new link can join without an account.</p>
        {error ? <p className="error" role="alert" data-component="GroupInviteLink">{error}</p> : null}
        <button type="button" className="button primary" disabled={!!busy} onClick={() => void run("create", () => actions.create(), "The link couldn’t be made. Try again.")} data-component="GroupInviteLink">
          {busy === "create" ? "Making link…" : "Make invite link"}
        </button>
      </div>
    );
  }
  return (
    <div className="gl" data-component="GroupInviteLink">
      <p className="gl-lead" data-component="GroupInviteLink">Anyone with this link can ask to join “{groupName}”, also without an account. They see messages from when they join.</p>
      <div className="gl-qr" data-component="GroupInviteLink">
        {qr ? <img src={qr} alt={`QR code to join ${groupName}`} data-component="GroupInviteLink" /> : <span data-component="GroupInviteLink">Preparing QR code…</span>}
      </div>
      <p className="gl-url" data-testid="group-invite-url" data-component="GroupInviteLink">{url}</p>
      <div className="gl-actions" data-component="GroupInviteLink">
        <button type="button" className="button primary" onClick={() => void share()} data-component="GroupInviteLink">
          <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M12 3v12M7 8l5-5 5 5M5 13v6h14v-6" /></svg>
          Share link
        </button>
        <button type="button" className="button outline" onClick={() => void copy()} data-component="GroupInviteLink">Copy link</button>
      </div>
      {members !== undefined && members >= GROUP_MEMBER_MAX ? (
        <p className="gl-full" role="status" data-component="GroupInviteLink">{groupFullText(members)}. The link admits no one until there’s room; requests wait.</p>
      ) : null}
      <p className="gl-meta" data-component="GroupInviteLink">
        {link.active ? expiryText(link.expiresAt) : "This link has stopped working"} · {link.joins === 1 ? "1 person joined" : `${link.joins} people joined`}{link.maxJoins ? ` of ${link.maxJoins}` : ""}
      </p>
      <div className="gl-settings" data-component="GroupInviteLink">
        <Choices title="Link works for" items={EXPIRY_CHOICES.map((c) => [c.days, c.label] as const)} selected={expiryChoice(link)} disabled={!!busy}
          pick={(days) => void run("expiry", () => actions.update({ expiresInDays: days }), "That didn’t work. Try again.")} />
        <Choices title="Who can join" items={[[1, "Approve each person who joins"], [0, "Anyone with the link can join"]] as const} selected={link.approval ? 1 : 0} disabled={!!busy}
          pick={(value) => void run("approval", () => actions.update({ approval: value === 1 }), "That didn’t work. Try again.")} />
        <Choices title="People who can join" items={MAX_JOIN_CHOICES.map((n) => [n, n ? `Up to ${n}` : "No limit"] as const)} selected={link.maxJoins ?? 0} disabled={!!busy}
          pick={(most) => void run("max", () => actions.update({ maxJoins: most }), "That didn’t work. Try again.")} />
      </div>
      {error ? <p className="error" role="alert" data-component="GroupInviteLink">{error}</p> : null}
      {confirm ? (
        <div className="gl-confirm" role="group" aria-label={confirm === "reset" ? "Reset the link" : "Turn off the link"} data-component="GroupInviteLink">
          <p data-component="GroupInviteLink">{confirm === "reset" ? "The current link stops working at once. People who haven’t joined yet need the new one." : "The link stops working at once. You can make a new one later."}</p>
          <div className="gl-actions" data-component="GroupInviteLink">
            <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm("")} data-component="GroupInviteLink">Cancel</button>
            {confirm === "reset" ? (
              <button type="button" className="button primary" disabled={!!busy} onClick={() => void run("reset", () => actions.create({ reset: true }), "The link couldn’t be reset. Try again.")} data-component="GroupInviteLink">{busy === "reset" ? "Resetting…" : "Reset link"}</button>
            ) : (
              <button type="button" className="button danger" disabled={!!busy} onClick={() => void run("revoke", async () => { await actions.revoke(); return null; }, "The link couldn’t be turned off. Try again.")} data-component="GroupInviteLink">{busy === "revoke" ? "Turning off…" : "Turn off link"}</button>
            )}
          </div>
        </div>
      ) : (
        <div className="gl-actions" data-component="GroupInviteLink">
          <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm("reset")} data-component="GroupInviteLink">Reset link</button>
          <button type="button" className="button outline danger-text" disabled={!!busy} onClick={() => setConfirm("revoke")} data-component="GroupInviteLink">Turn off link</button>
        </div>
      )}
      <p className="gl-privacy" data-component="GroupInviteLink">
        The link’s key stays in the link and on members’ devices, so the server can’t read the group’s name or let anyone in by itself. A member’s device checks each person who joins and adds them. Guests can send text and stickers and join calls; photos, videos, voice messages and files need a free account.
      </p>
    </div>
  );
}
