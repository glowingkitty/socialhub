import { useState } from "react";
import { t } from "#lib/i18n";
import type { PhotoConfirmation as Confirmation } from "#lib/backend/types";
import "./PhotoConfirmation.css";

interface Props {
  confirmation: Confirmation;
  own: boolean;
  onAnswer?: (check: string, yes: boolean) => Promise<void>;
  onUpdate?: () => void;
}

export default function PhotoConfirmation({ confirmation, own, onAnswer, onUpdate }: Props) {
  const [answered, setAnswered] = useState(false);
  const [sending, setSending] = useState(false);
  const [failed, setFailed] = useState(false);
  const { prompt, state, local_check: localCheck } = confirmation;
  const hasQuestion = !own && prompt && onAnswer && !answered;
  const needsUpdate = state === "not_confirmed";
  if (!hasQuestion && !needsUpdate && !own) return null;

  async function answer(yes: boolean) {
    if (!prompt || !onAnswer || sending) return;
    setSending(true);
    setFailed(false);
    try {
      await onAnswer(prompt, yes);
      setAnswered(true);
    } catch {
      setFailed(true);
    } finally {
      setSending(false);
    }
  }

  return <section className="photo-confirmation" aria-label={t("profile.photoConfirmationLabel")}>
    {hasQuestion ? <>
      <p>{t("profile.photoConfirmationQuestion")}</p>
      <div className="photo-confirmation-actions">
        <button type="button" className="button outline" disabled={sending} onClick={() => void answer(true)}>{t("common.yes")}</button>
        <button type="button" className="button outline" disabled={sending} onClick={() => void answer(false)}>{t("common.no")}</button>
      </div>
      {failed ? <p role="status">{t("profile.photoConfirmationFailed")}</p> : null}
    </> : null}
    {needsUpdate ? <>
      <p>{t("profile.photoNotConfirmed")}</p>
      {own ? <>
        <p>{t("profile.photoChooseRecent")}</p>
        {onUpdate ? <button type="button" className="button outline" onClick={onUpdate}>{t("profile.updatePhoto")}</button> : null}
      </> : null}
    </> : null}
    {own ? <p className="photo-confirmation-local">
      {localCheck === "attested" ? t("profile.photoCheckAttested") : t("profile.photoCheckUnverified")}
    </p> : null}
  </section>;
}
