/**
 * "Invite via link" (docs/specs/group-invite-links.md), inside Group info for admins: the link
 * with its QR code, Copy and Share, how long it works and how many people may join, Reset (a new
 * link; the old one stops at once) and Turn off. Apple: `GroupInviteLinkView.swift`.
 */
import { useEffect, useState } from "react";
import QRCode from "qrcode";
import BottomSheet from "./BottomSheet";
import { friendlyError } from "#lib/backend/errors";
import { GROUP_MEMBER_MAX } from "#lib/group-chats";
import { DEFAULT_EXPIRY_DAYS, EXPIRY_CHOICES, MAX_JOIN_CHOICES, expiryText, groupInviteUrl, type GroupInviteLink } from "#lib/group-invite";
import { t, useLanguage } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import type { Person } from "#lib/types";
import GroupInviteSheet from "./GroupInviteSheet";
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
  /** Most members. */
  max?: number;
}

/** "Invite people" from the top of a group chat: the same link view in its own bottom sheet. */
export function GroupInviteDialog({ onClose, ...props }: Props & { onClose: () => void }) {
  useLanguage();
  return (
    <BottomSheet heading={t("groups.invitePeople")} closeLabel={t("groups.a11yCloseInvite")} onClose={onClose}
      className="new-group-dialog group-invite-dialog" data-component="GroupInviteLink">
      <GroupInviteLink {...props} />
    </BottomSheet>
  );
}

/** "Invite people" from the top of a group chat. Refined design: people first, the link behind the QR button. */
export function GroupInvite({ people, onAdd, ...props }: Props & { members: number; people: Person[]; onAdd: (ids: string[]) => Promise<void>; onClose: () => void }) {
  const [link, setLink] = useState(!REFINED);
  return link ? <GroupInviteDialog {...props} />
    : <GroupInviteSheet groupName={props.groupName} members={props.members} people={people} onAdd={onAdd} onLink={() => setLink(true)} onDone={props.onClose} onClose={props.onClose} />;
}

const ICONS = {
  share: "M12 3v12M7 8l5-5 5 5M5 13v6h14v-6",
  link: "M10 14a4 4 0 0 0 6 0l3-3a4 4 0 0 0-6-6l-1 1M14 10a4 4 0 0 0-6 0l-3 3a4 4 0 0 0 6 6l1-1",
  check: "M5 13l4 4L19 7",
  calendar: "M4 6h16v14H4zM4 10h16M8 3v5M16 3v5",
  people: "M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3 20c0-4 3-6 6-6s6 2 6 6M16 5.5a3 3 0 0 1 0 5.5M17 14c2.5.5 4 2.5 4 6",
  shield: "M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6zM9 12l2 2 4-4",
  clock: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2",
  reset: "M20 12a8 8 0 1 1-3-6.2M20 3v5h-5",
  off: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9 9l6 6M15 9l-6 6",
} as const;

function Glyph({ name }: { name: keyof typeof ICONS }) {
  return (
    <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" data-component="GroupInviteLink">
      <path d={ICONS[name]} />
    </svg>
  );
}

/** One setting of the grouped list: icon, title and a select (Apple: a menu row). */
function Choices({ icon, title, items, selected, disabled, pick }: {
  icon: keyof typeof ICONS; title: string; items: readonly (readonly [number, string])[]; selected: number; disabled: boolean; pick: (value: number) => void;
}) {
  return (
    <label className="gl-row" data-component="GroupInviteLink">
      <Glyph name={icon} />
      <span data-component="GroupInviteLink">
        <span className="gl-row-title" data-component="GroupInviteLink">{title}</span>
        <select aria-label={title} value={selected} disabled={disabled} onChange={(event) => pick(Number(event.currentTarget.value))} data-component="GroupInviteLink">
          {items.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
        </select>
      </span>
    </label>
  );
}

/** The expiry choice closest to a link's remaining time (30 days for a fresh link). */
function expiryChoice(link: GroupInviteLink | null): number {
  if (!link?.expiresAt) return link ? 0 : DEFAULT_EXPIRY_DAYS;
  const days = (new Date(link.expiresAt).getTime() - Date.now()) / 86_400_000;
  return EXPIRY_CHOICES.filter((c) => c.days).reduce((best, c) => (Math.abs(c.days - days) < Math.abs(best - days) ? c.days : best), DEFAULT_EXPIRY_DAYS);
}

export default function GroupInviteLink({ groupName, actions, initial, onNotice, members, max = GROUP_MEMBER_MAX }: Props) {
  useLanguage();
  const [link, setLink] = useState<GroupInviteLink | null>(initial ?? null);
  const [loading, setLoading] = useState(initial === undefined);
  const [qr, setQr] = useState("");
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const [confirm, setConfirm] = useState<"" | "reset" | "revoke">("");
  const url = link ? groupInviteUrl(link) : "";
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    if (!copied) return;
    const timer = setTimeout(() => setCopied(false), 2000);
    return () => clearTimeout(timer);
  }, [copied]);

  useEffect(() => {
    if (initial !== undefined) return;
    let live = true;
    actions.load()
      .then((found) => (found ? found : actions.create()))
      .then((value) => live && setLink(value))
      .catch((failure) => live && setError(friendlyError(failure, t("groups.linkLoadError"))))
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
      setCopied(true);
      onNotice?.(t("groups.linkCopied"));
    } catch {
      setError(t("groups.linkCopyError"));
    }
  }
  async function share() {
    if (navigator.share) {
      try {
        await navigator.share({ title: groupName, text: t("groups.shareText", { name: groupName }), url });
      } catch {
      }
    } else await copy();
  }

  if (loading) return <p className="gl-status" role="status" data-component="GroupInviteLink">{t("groups.linkPreparing")}</p>;
  if (!link) {
    return (
      <div className="gl" data-component="GroupInviteLink">
        <p data-component="GroupInviteLink">{t("groups.linkOff")}</p>
        {error ? <p className="error" role="alert" data-component="GroupInviteLink">{error}</p> : null}
        <button type="button" className="button primary" disabled={!!busy} onClick={() => void run("create", () => actions.create(), t("groups.linkCreateError"))} data-component="GroupInviteLink">
          {busy === "create" ? t("groups.linkMaking") : t("groups.linkMake")}
        </button>
      </div>
    );
  }
  return (
    <div className="gl" data-component="GroupInviteLink">
      <p className="gl-lead" data-component="GroupInviteLink">{t("groups.linkLead", { name: groupName })}</p>
      <div className="gl-qr" data-component="GroupInviteLink">
        {qr ? <img src={qr} alt={t("groups.qrAlt", { name: groupName })} data-testid="group-invite-url" data-url={url} data-component="GroupInviteLink" /> : <span data-component="GroupInviteLink">{t("groups.qrPreparing")}</span>}
      </div>
      <div className="gl-actions" data-component="GroupInviteLink">
        <button type="button" className="button primary" onClick={() => void share()} data-component="GroupInviteLink">
          <Glyph name="share" />
          {t("groups.shareLink")}
        </button>
        <button type="button" className="button outline" onClick={() => void copy()} data-component="GroupInviteLink">
          <Glyph name={copied ? "check" : "link"} />
          {copied ? t("groups.linkCopied") : t("groups.copyLink")}
        </button>
      </div>
      {members !== undefined && members >= max ? (
        <p className="gl-full" role="status" data-component="GroupInviteLink">{t("groups.fullLinkWaits", { count: members, max })}</p>
      ) : null}
      <p className="gl-meta" data-component="GroupInviteLink">
        <span data-component="GroupInviteLink"><Glyph name="calendar" />{link.active ? expiryText(link.expiresAt) : t("groups.linkStopped")}</span>
        <span data-component="GroupInviteLink"><Glyph name="people" />{link.maxJoins ? t("groups.joinedCountOf", { count: link.joins, max: link.maxJoins }) : t("groups.joinedCount", { count: link.joins })}</span>
      </p>
      <div className="gl-settings" data-component="GroupInviteLink">
        <h3 data-component="GroupInviteLink">{t("groups.linkSettings")}</h3>
        <Choices icon="shield" title={t("groups.whoCanJoin")} items={[[1, t("groups.approveEach")], [0, t("groups.anyoneCanJoin")]] as const} selected={link.approval ? 1 : 0} disabled={!!busy}
          pick={(value) => void run("approval", () => actions.update({ approval: value === 1 }), t("groups.settingError"))} />
        <Choices icon="clock" title={t("groups.linkExpires")} items={EXPIRY_CHOICES.map((c) => [c.days, t(c.labelKey)] as const)} selected={expiryChoice(link)} disabled={!!busy}
          pick={(days) => void run("expiry", () => actions.update({ expiresInDays: days }), t("groups.settingError"))} />
        <Choices icon="people" title={t("groups.maxPeople")} items={MAX_JOIN_CHOICES.map((n) => [n, n ? t("groups.upTo", { count: n }) : t("groups.noLimit")] as const)} selected={link.maxJoins ?? 0} disabled={!!busy}
          pick={(most) => void run("max", () => actions.update({ maxJoins: most }), t("groups.settingError"))} />
      </div>
      {error ? <p className="error" role="alert" data-component="GroupInviteLink">{error}</p> : null}
      {confirm ? (
        <div className="gl-confirm" role="group" aria-label={confirm === "reset" ? t("groups.a11yResetLink") : t("groups.a11yTurnOffLink")} data-component="GroupInviteLink">
          <p data-component="GroupInviteLink">{confirm === "reset" ? t("groups.resetConfirm") : t("groups.revokeConfirm")}</p>
          <div className="gl-actions" data-component="GroupInviteLink">
            <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm("")} data-component="GroupInviteLink">{t("common.cancel")}</button>
            {confirm === "reset" ? (
              <button type="button" className="button primary" disabled={!!busy} onClick={() => void run("reset", () => actions.create({ reset: true }), t("groups.resetError"))} data-component="GroupInviteLink">{busy === "reset" ? t("groups.resetting") : t("groups.resetLink")}</button>
            ) : (
              <button type="button" className="button danger" disabled={!!busy} onClick={() => void run("revoke", async () => { await actions.revoke(); return null; }, t("groups.revokeError"))} data-component="GroupInviteLink">{busy === "revoke" ? t("groups.turningOff") : t("groups.turnOffLink")}</button>
            )}
          </div>
        </div>
      ) : (
        <div className="gl-settings" data-component="GroupInviteLink">
          <h3 data-component="GroupInviteLink">{t("groups.manageLink")}</h3>
          <button type="button" className="gl-row" disabled={!!busy} onClick={() => setConfirm("reset")} data-component="GroupInviteLink"><Glyph name="reset" />{t("groups.resetLink")}</button>
          <button type="button" className="gl-row danger-text" disabled={!!busy} onClick={() => setConfirm("revoke")} data-component="GroupInviteLink"><Glyph name="off" />{t("groups.turnOffLink")}</button>
        </div>
      )}
      <p className="gl-privacy" data-component="GroupInviteLink">
        {t("groups.linkPrivacy")}
      </p>
    </div>
  );
}
