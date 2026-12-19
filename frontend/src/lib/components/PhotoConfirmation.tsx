import { useState } from "react";
import { t } from "#lib/i18n";
import type { PhotoConfirmation as Confirmation } from "#lib/backend/types";
import { explainerText, questionText, type PhotoAnswer, type QuestionContext } from "#lib/photo-questions";
import PhotoQuestion from "./PhotoQuestion";
import "./PhotoConfirmation.css";

interface Props {
  confirmation: Confirmation;
  own: boolean;
  /** Where and when you met them, from this device's own data (lib/photo-question-context.ts). */
  context?: QuestionContext;
  onAnswer?: (check: string, answer: PhotoAnswer) => Promise<void>;
  onUpdate?: () => void;
}

export default function PhotoConfirmation({ confirmation, own, context, onAnswer, onUpdate }: Props) {
  const [answered, setAnswered] = useState(false);
  const { prompt, state, local_check: localCheck } = confirmation;
  const hasQuestion = !own && prompt && onAnswer && !answered;
  const needsUpdate = state === "not_confirmed";
  if (!hasQuestion && !needsUpdate && !own) return null;
  const words = context ?? { name: "" };

  return <section className="photo-confirmation" aria-label={t("profile.photoConfirmationLabel")}>
    {hasQuestion ? <PhotoQuestion name={words.name} question={questionText(words, new Date())} explainer={explainerText(words)}
      onAnswer={(answer) => onAnswer(prompt, answer)} onDone={() => setAnswered(true)} /> : null}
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
