/**
 * The content of the group invite sheet (GroupJoinSheet.tsx): the group's photo, name and member
 * count, the name and terms when this device has no identity yet, "Join group", waiting and
 * link problems. Apple: `GroupJoinSheet.swift`.
 */
import { useState, type FormEvent, type ReactNode } from "react";
import type { GroupInvitePreview, JoinWaiting } from "#lib/group-invite";
import { LegalDialog, legalHref, type LegalDoc } from "#lib/legal/LegalDocument";
import { avatarPlaceholder } from "#lib/media";
import { PRIVATE_NAME_MAX, privateNameProblem } from "./PrivateNameField";
import "./LocalProfileSheet.css";
import { t, tRich, useLanguage } from "#lib/i18n";
import "./GroupJoinSheet.css";

export type JoinStage = "loading" | "ready" | "joining" | "waiting" | "error";

interface PanelProps {
  preview: GroupInvitePreview | null;
  stage: JoinStage;
  /** While waiting: an admin's approval, room in the group, or a member's device. */
  waiting?: JoinWaiting;
  error: string;
  /** Ask for the name and the terms in this sheet (no identity on this device yet). */
  needsProfile: boolean;
  initialName?: string;
  onJoin: (name: string) => void;
  onClose: () => void;
}

/** The sheet's content (also the component preview). */
export default function GroupJoinPanel({ preview, stage, waiting, error, needsProfile, initialName = "", onJoin, onClose }: PanelProps) {
  useLanguage();
  const [name, setName] = useState(initialName);
  const [agreed, setAgreed] = useState(false);
  const [touched, setTouched] = useState(false);
  const [doc, setDoc] = useState<LegalDoc | null>(null);
  const problem = needsProfile ? privateNameProblem(name, true) : "";
  const busy = stage === "joining" || stage === "waiting";
  function submit(event: FormEvent) {
    event.preventDefault();
    setTouched(true);
    if (busy || (needsProfile && (problem || !agreed))) return;
    onJoin(name.trim());
  }
  const link = (target: LegalDoc) => (chunks: ReactNode[]) => (
    <a href={legalHref(target)} onClick={(event) => { event.preventDefault(); setDoc(target); }}>{chunks}</a>
  );
  if (stage === "error") {
    return (
      <div className="local-profile-form gj" data-component="GroupJoinSheet">
        <h2 id="group-join-title">{preview ? preview.name : t("groups.inviteLink")}</h2>
        <p role="alert" className="gj-problem">{error}</p>
        <div className="local-profile-actions">
          <button type="button" className="button primary" onClick={onClose}>{t("common.close")}</button>
        </div>
      </div>
    );
  }
  if (!preview) {
    return (
      <div className="local-profile-form gj" data-component="GroupJoinSheet">
        <h2 id="group-join-title" className="sr-only">{t("groups.openingInviteLink")}</h2>
        <p role="status" className="local-profile-note">{t("groups.openingInvite")}</p>
      </div>
    );
  }
  return (
    <form className="local-profile-form gj" onSubmit={submit} aria-labelledby="group-join-title" noValidate data-component="GroupJoinSheet">
      <div className="gj-head">
        <img className="gj-photo" src={preview.photo || avatarPlaceholder(`group/${preview.chatId}`, preview.name)} alt={preview.photo ? t("groups.a11yPhoto") : ""} />
        <h2 id="group-join-title">{preview.name}</h2>
        <p className="local-profile-note">{t("groups.membersEncrypted", { count: preview.members })}</p>
      </div>
      <p className="local-profile-note">{t("groups.joinNote")}</p>
      {needsProfile ? (
        <>
          <label className="local-profile-field">
            <span>{t("groups.yourName")}</span>
            <input name="name" autoComplete="given-name" autoCapitalize="words" maxLength={PRIVATE_NAME_MAX} placeholder={t("groups.namePlaceholderPerson")}
              required value={name} disabled={busy} aria-invalid={touched && !!problem} aria-describedby="group-join-name-help"
              onChange={(event) => setName(event.currentTarget.value)} />
          </label>
          <p id="group-join-name-help" className={touched && problem ? "local-profile-error" : "local-profile-help"} role={touched && problem ? "alert" : undefined}>
            {touched && problem ? problem : t("groups.nameHelp")}
          </p>
          <label className="local-profile-consent">
            <input type="checkbox" required checked={agreed} disabled={busy} aria-invalid={touched && !agreed} onChange={(event) => setAgreed(event.currentTarget.checked)} />
            <span>{tRich("groups.consent", { terms: link("terms"), privacy: link("privacy") })}</span>
          </label>
          {touched && !agreed ? <p className="local-profile-error" role="alert">{t("groups.consentMissing")}</p> : null}
        </>
      ) : null}
      {preview.full ? <p className="local-profile-error" role="alert">{t("groups.fullAskAdmin", { count: preview.members, max: preview.capacity })}</p> : null}
      {preview.approval && stage !== "waiting" && !preview.full ? <p className="local-profile-note">{t("groups.approvalNote")}</p> : null}
      {error ? <p className="local-profile-error" role="alert">{error}</p> : null}
      {stage === "waiting" ? (
        <p role="status" className="local-profile-note gj-waiting">
          {waiting === "approval" ? t("groups.waitingApproval")
            : waiting === "room" ? t("groups.waitingRoom", { max: preview.capacity })
            : t("groups.waitingDevice")}
        </p>
      ) : null}
      <div className="local-profile-actions">
        <button type="button" className="button outline" onClick={onClose}>{busy ? t("common.cancel") : t("groups.notNow")}</button>
        <button type="submit" className="button primary" disabled={busy || preview.full} data-incomplete={(needsProfile && (!!problem || !agreed)) || undefined}>
          {stage === "joining" || stage === "waiting" ? t("groups.joining") : t("groups.joinGroup")}
        </button>
      </div>
      {doc ? <LegalDialog doc={doc} onClose={() => setDoc(null)} /> : null}
    </form>
  );
}
