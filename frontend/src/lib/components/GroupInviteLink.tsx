/**
 * "Invite via link" (docs/specs/group-invite-links.md), inside Group info for admins: the link
 * with its QR code, Copy and Share, how long it works and how many people may join, Reset (a new
 * link; the old one stops at once) and Turn off. Apple: `GroupInviteLinkView.swift`.
 */
import { useEffect, useState } from "react";
import QRCode from "qrcode";
import Modal from "#lib/Modal";
import { friendlyError } from "#lib/backend/errors";
import { GROUP_MEMBER_MAX } from "#lib/group-chats";
import { DEFAULT_EXPIRY_DAYS, EXPIRY_CHOICES, MAX_JOIN_CHOICES, expiryText, groupInviteUrl, type GroupInviteLink } from "#lib/group-invite";
import { t, useLanguage } from "#lib/i18n";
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
  useLanguage();
  return (
    <Modal aria-labelledby="group-invite-title" onClose={onClose} className="new-group-dialog group-invite-dialog" data-component="GroupInviteLink">
      <div className="ng-heading" data-component="GroupInviteLink">
        <h2 id="group-invite-title" data-component="GroupInviteLink">{t("groups.invitePeople")}</h2>
        <button type="button" className="ng-close" aria-label={t("groups.a11yCloseInvite")} onClick={onClose} data-component="GroupInviteLink">×</button>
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
  useLanguage();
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
        {qr ? <img src={qr} alt={t("groups.qrAlt", { name: groupName })} data-component="GroupInviteLink" /> : <span data-component="GroupInviteLink">{t("groups.qrPreparing")}</span>}
      </div>
      <p className="gl-url" data-testid="group-invite-url" data-component="GroupInviteLink">{url}</p>
      <div className="gl-actions" data-component="GroupInviteLink">
        <button type="button" className="button primary" onClick={() => void share()} data-component="GroupInviteLink">
          <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M12 3v12M7 8l5-5 5 5M5 13v6h14v-6" /></svg>
          {t("groups.shareLink")}
        </button>
        <button type="button" className="button outline" onClick={() => void copy()} data-component="GroupInviteLink">{t("groups.copyLink")}</button>
      </div>
      {members !== undefined && members >= GROUP_MEMBER_MAX ? (
        <p className="gl-full" role="status" data-component="GroupInviteLink">{t("groups.fullLinkWaits", { count: members, max: GROUP_MEMBER_MAX })}</p>
      ) : null}
      <p className="gl-meta" data-component="GroupInviteLink">
        {link.active ? expiryText(link.expiresAt) : t("groups.linkStopped")} · {link.maxJoins ? t("groups.joinedCountOf", { count: link.joins, max: link.maxJoins }) : t("groups.joinedCount", { count: link.joins })}
      </p>
      <div className="gl-settings" data-component="GroupInviteLink">
        <Choices title={t("groups.linkWorksFor")} items={EXPIRY_CHOICES.map((c) => [c.days, t(c.labelKey)] as const)} selected={expiryChoice(link)} disabled={!!busy}
          pick={(days) => void run("expiry", () => actions.update({ expiresInDays: days }), t("groups.settingError"))} />
        <Choices title={t("groups.whoCanJoin")} items={[[1, t("groups.approveEach")], [0, t("groups.anyoneCanJoin")]] as const} selected={link.approval ? 1 : 0} disabled={!!busy}
          pick={(value) => void run("approval", () => actions.update({ approval: value === 1 }), t("groups.settingError"))} />
        <Choices title={t("groups.peopleWhoCanJoin")} items={MAX_JOIN_CHOICES.map((n) => [n, n ? t("groups.upTo", { count: n }) : t("groups.noLimit")] as const)} selected={link.maxJoins ?? 0} disabled={!!busy}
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
        <div className="gl-actions" data-component="GroupInviteLink">
          <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm("reset")} data-component="GroupInviteLink">{t("groups.resetLink")}</button>
          <button type="button" className="button outline danger-text" disabled={!!busy} onClick={() => setConfirm("revoke")} data-component="GroupInviteLink">{t("groups.turnOffLink")}</button>
        </div>
      )}
      <p className="gl-privacy" data-component="GroupInviteLink">
        {t("groups.linkPrivacy")}
      </p>
    </div>
  );
}
