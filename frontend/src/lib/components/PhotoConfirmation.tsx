import { useState } from "react";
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

  return <section className="photo-confirmation" aria-label="Profile photo confirmation">
    {hasQuestion ? <>
      <p>Does this photo look like them?</p>
      <div className="photo-confirmation-actions">
        <button type="button" className="button outline" disabled={sending} onClick={() => void answer(true)}>Yes</button>
        <button type="button" className="button outline" disabled={sending} onClick={() => void answer(false)}>No</button>
      </div>
      {failed ? <p role="status">We couldn’t save your answer. Try again.</p> : null}
    </> : null}
    {needsUpdate ? <>
      <p>Photo not confirmed</p>
      {own ? <>
        <p>Choose a recent photo that clearly looks like you.</p>
        {onUpdate ? <button type="button" className="button outline" onClick={onUpdate}>Update photo</button> : null}
      </> : null}
    </> : null}
    {own ? <p className="photo-confirmation-local">
      {localCheck === "attested" ? "On-device check attested" : "On-device check unverified"}
    </p> : null}
  </section>;
}
