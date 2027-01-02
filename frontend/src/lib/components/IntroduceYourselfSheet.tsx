/**
 * "Introduce yourself" (owner, 1 Jan 2027): the one sheet for whenever someone without an account
 * does something that needs a guest profile: a first message, joining an event or a group by link,
 * showing their own code. Asked once; the button finishes the action. A face picture is needed
 * unless Lockdown mode is on. Native: IntroduceYourselfSheet.swift.
 */
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { LegalDialog, legalHref, type LegalDoc } from "#lib/legal/LegalDocument";
import { t, tRich, useLanguage } from "#lib/i18n";
import { prepareGuestPicture } from "#lib/guest-picture";
import { REJECTION_TEXT, type ProfileImageRejection } from "#lib/profile-images";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import { ImageFileInput } from "./ImageUpload";
import Lucide, { type LucideName } from "./Lucide";
import { PRIVATE_NAME_MAX, privateNameProblem } from "./PrivateNameField";
import RoundButton from "./RoundButton";
import "./IntroduceYourselfSheet.css";

export interface IntroduceYourselfSheetProps {
  /** What the button finishes: "Send to Lena", "Join event". */
  action: string;
  actionIcon: LucideName;
  initialName?: string;
  /** Lockdown mode is on: no face picture, and the name may stay empty. */
  lockdown?: boolean;
  /** The action is running: nothing can be changed or closed. */
  busy?: boolean;
  /** The action failed; what was entered stays. */
  error?: string;
  onSubmit: (profile: { name: string; picture: Blob | null }) => void;
  /** Opens the Lockdown page. */
  onLockdown: () => void;
  onClose: () => void;
  /** Checks and crops the chosen picture on this device (replaced in previews). */
  prepare?: typeof prepareGuestPicture;
}

export default function IntroduceYourselfSheet({ action, actionIcon, initialName = "", lockdown, busy, error, onSubmit, onLockdown, onClose, prepare = prepareGuestPicture }: IntroduceYourselfSheetProps) {
  useLanguage();
  const input = useRef<HTMLInputElement>(null);
  const [name, setName] = useState(initialName);
  const [agreed, setAgreed] = useState(false);
  const [picture, setPicture] = useState<Blob | null>(null);
  const [shown, setShown] = useState("");
  const [checking, setChecking] = useState(false);
  const [refused, setRefused] = useState<ProfileImageRejection | null>(null);
  const [doc, setDoc] = useState<LegalDoc | null>(null);
  const turn = useRef(0);
  useEffect(() => () => { turn.current++; }, []);
  useEffect(() => {
    if (!picture) return setShown("");
    const url = URL.createObjectURL(picture);
    setShown(url);
    return () => URL.revokeObjectURL(url);
  }, [picture]);

  const ready = !privateNameProblem(name, !lockdown) && agreed && (!!picture || !!lockdown) && !checking && !busy;
  async function choose(file: File) {
    const mine = ++turn.current;
    setChecking(true);
    setRefused(null);
    const result = await prepare(file);
    if (mine !== turn.current) return;
    setChecking(false);
    if ("picture" in result) setPicture(result.picture);
    else setRefused(result.reason);
  }
  function submit(event: FormEvent) {
    event.preventDefault();
    if (ready) onSubmit({ name: name.trim(), picture: lockdown ? null : picture });
  }
  const link = (target: LegalDoc, text: ReactNode) =>
    <a href={legalHref(target)} onClick={(event) => { event.preventDefault(); setDoc(target); }}>{text}</a>;
  const pick = () => input.current?.click();

  return <BottomSheet className="introduce-sheet" heading={t("profile.introduceTitle")} note={t("profile.introduceOnce")} closeDisabled={busy} onClose={onClose} data-component="IntroduceYourselfSheet">
    <form className="introduce-body" onSubmit={submit} noValidate>
      {lockdown ? null : <div className="introduce-picture" data-checking={checking || undefined}>
        {shown ? <img src={shown} alt={t("profile.introducePictureAlt")} /> : <span className="introduce-empty"><Lucide name="user" size={46} /></span>}
        <RoundButton icon="camera" tone="primary" size={40} label={t(picture ? "profile.changePhoto" : "profile.choosePrivatePhotoShort")} disabled={checking || busy} onClick={pick} />
        <ImageFileInput ref={input} label={t("profile.choosePrivatePhotoShort")} hidden disabled={checking || busy} onChoose={(file) => void choose(file)} />
      </div>}
      {checking ? <p className="introduce-hint" role="status">{t("profile.checkingPhoto")}</p>
        : refused ? <p className="introduce-hint" role="alert">{REJECTION_TEXT[refused]}</p> : null}
      <label className="introduce-name">
        <span>{t("profile.introduceName")}</span>
        <input name="name" autoComplete="given-name" autoCapitalize="words" maxLength={PRIVATE_NAME_MAX} value={name} disabled={busy}
          aria-describedby="introduce-name-help" onChange={(event) => setName(event.currentTarget.value)} />
      </label>
      <p id="introduce-name-help" className="introduce-hint">{t("profile.introduceNameHelp")}</p>
      <ul className="introduce-notes">
        <li><Lucide name="lock" size={18} />{t("profile.introduceEncrypted")}</li>
        <li><Lucide name="eye" size={18} />{t("profile.introduceSeen")}</li>
      </ul>
      <label className="introduce-consent">
        <input type="checkbox" checked={agreed} disabled={busy} onChange={(event) => setAgreed(event.currentTarget.checked)} />
        <span>{tRich("profile.consentLabel", { terms: (text) => link("terms", text), privacy: (text) => link("privacy", text) })}</span>
      </label>
      {error ? <p className="introduce-hint" role="alert">{error}</p> : null}
      <MainButton type="submit" icon={actionIcon} label={action} disabled={!ready} aria-busy={busy || undefined} />
      {lockdown ? null : <button type="button" className="introduce-lockdown" disabled={busy} onClick={onLockdown}>{t("profile.introduceLockdown")}</button>}
    </form>
    {doc ? <LegalDialog doc={doc} onClose={() => setDoc(null)} /> : null}
  </BottomSheet>;
}
