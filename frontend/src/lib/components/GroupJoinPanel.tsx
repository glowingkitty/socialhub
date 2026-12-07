/**
 * The content of the group invite sheet (GroupJoinSheet.tsx): the group's photo, name and member
 * count, the name and terms when this device has no identity yet, "Join group", waiting and
 * link problems. Apple: `GroupJoinSheet.swift`.
 */
import { useState, type FormEvent } from "react";
import type { GroupInvitePreview, JoinWaiting } from "#lib/group-invite";
import { LegalDialog, legalHref, type LegalDoc } from "#lib/legal/LegalDocument";
import { avatarPlaceholder } from "#lib/media";
import { PRIVATE_NAME_MAX, privateNameProblem } from "./PrivateNameField";
import "./LocalProfileSheet.css";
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
  const link = (target: LegalDoc, text: string) => (
    <a href={legalHref(target)} onClick={(event) => { event.preventDefault(); setDoc(target); }}>{text}</a>
  );
  if (stage === "error") {
    return (
      <div className="local-profile-form gj" data-component="GroupJoinSheet">
        <h2 id="group-join-title">{preview ? preview.name : "Invite link"}</h2>
        <p role="alert" className="gj-problem">{error}</p>
        <div className="local-profile-actions">
          <button type="button" className="button primary" onClick={onClose}>Close</button>
        </div>
      </div>
    );
  }
  if (!preview) {
    return (
      <div className="local-profile-form gj" data-component="GroupJoinSheet">
        <h2 id="group-join-title" className="sr-only">Opening invite link</h2>
        <p role="status" className="local-profile-note">Opening the invite…</p>
      </div>
    );
  }
  return (
    <form className="local-profile-form gj" onSubmit={submit} aria-labelledby="group-join-title" noValidate data-component="GroupJoinSheet">
      <div className="gj-head">
        <img className="gj-photo" src={preview.photo || avatarPlaceholder(`group/${preview.chatId}`, preview.name)} alt={preview.photo ? "Group photo" : ""} />
        <h2 id="group-join-title">{preview.name}</h2>
        <p className="local-profile-note">{preview.members === 1 ? "1 member" : `${preview.members} members`} · end-to-end encrypted</p>
      </div>
      <p className="local-profile-note">You’ll see messages from when you join. No account needed.</p>
      {needsProfile ? (
        <>
          <label className="local-profile-field">
            <span>Your name</span>
            <input name="name" autoComplete="given-name" autoCapitalize="words" maxLength={PRIVATE_NAME_MAX} placeholder="e.g. Anna"
              required value={name} disabled={busy} aria-invalid={touched && !!problem} aria-describedby="group-join-name-help"
              onChange={(event) => setName(event.currentTarget.value)} />
          </label>
          <p id="group-join-name-help" className={touched && problem ? "local-profile-error" : "local-profile-help"} role={touched && problem ? "alert" : undefined}>
            {touched && problem ? problem : "How the group sees you. End-to-end encrypted; it stays on this device until you create an account."}
          </p>
          <label className="local-profile-consent">
            <input type="checkbox" required checked={agreed} disabled={busy} aria-invalid={touched && !agreed} onChange={(event) => setAgreed(event.currentTarget.checked)} />
            <span>I’m 16 or older and accept the {link("terms", "Terms of Use")} and the {link("privacy", "Privacy Policy")}</span>
          </label>
          {touched && !agreed ? <p className="local-profile-error" role="alert">Accept the Terms of Use and the Privacy Policy to join.</p> : null}
        </>
      ) : null}
      {preview.full ? <p className="local-profile-error" role="alert">Group is full ({preview.members}/{preview.capacity}). Ask an admin to make room.</p> : null}
      {preview.approval && stage !== "waiting" && !preview.full ? <p className="local-profile-note">An admin approves each person who joins.</p> : null}
      {error ? <p className="local-profile-error" role="alert">{error}</p> : null}
      {stage === "waiting" ? (
        <p role="status" className="local-profile-note gj-waiting">
          {waiting === "approval" ? "Asked to join. Waiting for an admin to accept you… You can leave this open."
            : waiting === "room" ? `Accepted. Group is full (${preview.capacity}/${preview.capacity}), so you’re added as soon as there’s room.`
            : "Waiting for a member’s device to add you… This usually takes a few seconds."}
        </p>
      ) : null}
      <div className="local-profile-actions">
        <button type="button" className="button outline" onClick={onClose}>{busy ? "Cancel" : "Not now"}</button>
        <button type="submit" className="button primary" disabled={busy || preview.full} data-incomplete={(needsProfile && (!!problem || !agreed)) || undefined}>
          {stage === "joining" ? "Joining…" : stage === "waiting" ? "Joining…" : "Join group"}
        </button>
      </div>
      {doc ? <LegalDialog doc={doc} onClose={() => setDoc(null)} /> : null}
    </form>
  );
}
