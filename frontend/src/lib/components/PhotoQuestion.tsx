/**
 * A routine photo question (lib/photo-questions.ts): the short explainer, the photo, the question
 * with where and when you met (worked out on this device), the three answers and "Learn more"
 * (the privacy policy's section on profile photo checks). Used in the sheet opened from the Chats
 * card and on the person's profile. Apple: Features/Profile/PhotoQuestionView.swift.
 */
import { useState } from "react";
import { t } from "#lib/i18n";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { LEARN_MORE_SECTION, type PhotoAnswer } from "#lib/photo-questions";
import ActionIcon from "./ActionIcon";
import "./PhotoQuestion.css";

export interface PhotoQuestionProps {
  name: string;
  question: string;
  explainer: string;
  /** The person's private photo as this device shows it (decrypted here). */
  photo?: string;
  onAnswer: (answer: PhotoAnswer) => Promise<void>;
  /** After a saved answer (the sheet closes). */
  onDone?: (answer: PhotoAnswer) => void;
}

const ANSWERS: { answer: PhotoAnswer; key: "notifications.photoQuestionYes" | "notifications.photoQuestionNo" | "notifications.photoQuestionUnsure"; icon: "yes" | "no" | "unsure" }[] = [
  { answer: "yes", key: "notifications.photoQuestionYes", icon: "yes" },
  { answer: "no", key: "notifications.photoQuestionNo", icon: "no" },
  { answer: "unsure", key: "notifications.photoQuestionUnsure", icon: "unsure" },
];

export default function PhotoQuestion({ name, question, explainer, photo, onAnswer, onDone }: PhotoQuestionProps) {
  const [sending, setSending] = useState(false);
  const [failed, setFailed] = useState(false);
  const [done, setDone] = useState(false);
  const [legal, setLegal] = useState(false);

  async function answer(value: PhotoAnswer) {
    if (sending) return;
    setSending(true);
    setFailed(false);
    try {
      await onAnswer(value);
      setDone(true);
      onDone?.(value);
    } catch {
      setFailed(true);
    } finally {
      setSending(false);
    }
  }

  if (done) return <p className="photo-question-thanks" role="status" data-component="PhotoQuestion">{t("notifications.photoQuestionThanks")}</p>;
  return <div className="photo-question" data-component="PhotoQuestion">
    <p className="photo-question-explainer">{explainer}{" "}
      <button type="button" className="photo-question-learn" onClick={() => setLegal(true)}>{t("notifications.photoQuestionLearnMore")}</button>
    </p>
    {photo ? <img className="photo-question-photo" src={photo} alt={name ? t("notifications.photoQuestionPhotoAlt", { name }) : t("notifications.photoQuestionPhotoAltAnon")} /> : null}
    <p className="photo-question-text">{question}</p>
    <div className="photo-question-actions">
      {ANSWERS.map(({ answer: value, key, icon }) => (
        <button key={value} type="button" className={value === "yes" ? "button primary" : "button outline"} disabled={sending}
          data-answer={value} onClick={() => void answer(value)}>
          <ActionIcon name={icon} size={18} />{t(key)}
        </button>
      ))}
    </div>
    {failed ? <p role="status">{t("notifications.photoQuestionFailed")}</p> : null}
    {legal ? <LegalDialog doc="privacy" section={LEARN_MORE_SECTION} onClose={() => setLegal(false)} /> : null}
  </div>;
}
