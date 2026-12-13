/**
 * Settings → Privacy → Audio in posts for Everyone (docs/specs/posting.md "Audio clips"): shows
 * the account's one-time public audio decision and resets it, so the next public post with a
 * clip asks again. Native: PublicAudioSettingView in Settings.
 */
import { useEffect, useState } from "react";
import { REAL_BACKEND } from "#lib/backend";
import { session } from "#lib/backend/real";
import { t } from "#lib/i18n";
import { loadPublicAudioChoice, localPublicAudioChoice, savePublicAudioChoice, type PublicAudioChoice } from "#lib/public-audio-choice";
import "./MessageRequestSettings.css";

export default function PublicAudioSetting() {
  const account = REAL_BACKEND && session.phase === "signed_in" ? session.status?.account?.id ?? null : null;
  const [choice, setChoice] = useState<PublicAudioChoice | null>(() => localPublicAudioChoice(account));
  const [status, setStatus] = useState("");
  useEffect(() => {
    let active = true;
    void loadPublicAudioChoice(account).then((value) => { if (active) setChoice(value); });
    return () => { active = false; };
  }, [account]);

  async function reset() {
    setStatus("");
    const before = choice;
    setChoice(null);
    try {
      await savePublicAudioChoice(account, null);
      setStatus(t("privacy.saved"));
    } catch {
      setChoice(before);
      setStatus(t("privacy.saveSettingFailed"));
    }
  }
  return (
    <div className="message-request-settings" role="group" aria-labelledby="public-audio-setting-title" data-component="PublicAudioSetting">
      <h3 id="public-audio-setting-title">{t("privacy.publicAudioTitle")}</h3>
      <p className="note">{t(choice === "audio" ? "privacy.publicAudioChoseAudio"
        : choice === "transcript" ? "privacy.publicAudioChoseTranscript" : "privacy.publicAudioUnset")}</p>
      {choice && <button type="button" className="button outline" onClick={() => void reset()}>{t("privacy.publicAudioAskAgain")}</button>}
      <p className="status" role="status">{status}</p>
    </div>
  );
}
