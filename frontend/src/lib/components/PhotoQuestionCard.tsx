/**
 * A routine photo question at the top of Chats (lib/photo-questions.ts): browsers have no local
 * notifications, so the question the server offered shows here, never at night and within the
 * catch-up cap, worded from this device's own contacts. "Answer" opens the sheet with the photo
 * and the three answers. Apple: a local notification (PhotoQuestionScheduler.swift).
 */
import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import { catchUp, commitCatchUp, noteNudged } from "#lib/catch-up";
import { t } from "#lib/i18n";
import { photoQuestions, questionContext, refreshPhotoQuestions } from "#lib/photo-question-context";
import { explainerText, markKey, nextQuestion, questionText, type PhotoAnswer } from "#lib/photo-questions";
import { useStore } from "#lib/store";
import PhotoQuestionSheet from "./PhotoQuestionSheet";
import "./CatchUpSettings.css";

export default function PhotoQuestionCard() {
  useStore();
  const [open, setOpen] = useState(false);
  useEffect(() => { void refreshPhotoQuestions(); }, []);
  const now = new Date();
  const pick = nextQuestion(photoQuestions.offered, catchUp.state, now, (person) => !!questionContext(person).person);
  const key = pick ? markKey(pick.person) : null;
  // Shown: it counts as one of the week's nudges (the catch-up cap, synced to the other devices).
  useEffect(() => {
    if (!key || catchUp.state.marks[key]?.nudgedAt !== undefined) return;
    const next = structuredClone(catchUp.state);
    const at = Math.floor(Date.now() / 1000);
    noteNudged(next, key, at, at);
    commitCatchUp(next);
  }, [key]);
  if (!pick) return null;
  const { person, context } = questionContext(pick.person);
  const question = questionText(context, now);

  async function answer(value: PhotoAnswer) {
    if (!pick) return;
    await backend().profileImages?.confirmPhoto?.(pick.person, pick.check_id, value);
  }
  function done() {
    photoQuestions.offered = photoQuestions.offered.filter((q) => q.check_id !== pick?.check_id);
    setOpen(false);
  }

  return <section className="catch-up-card photo-question-card" aria-label={t("notifications.photoQuestionTitle")} data-component="PhotoQuestionCard" data-testid="photo-question-card">
    <h3>{t("notifications.photoQuestionTitle")}</h3>
    <p>{question}</p>
    <div className="actions">
      <button type="button" className="button primary" onClick={() => setOpen(true)}>{t("notifications.photoQuestionOpen")}</button>
    </div>
    {open ? <PhotoQuestionSheet name={context.name} question={question} explainer={explainerText(context)} photo={person?.avatar || undefined}
      onAnswer={answer} onDone={() => window.setTimeout(done, 1200)} onClose={() => setOpen(false)} /> : null}
  </section>;
}
