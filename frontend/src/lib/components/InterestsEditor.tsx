import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { demo } from "#lib/demo";
import { t, useLanguage } from "#lib/i18n";
import { ownInterests, type OwnInterest } from "#lib/interests";
import { useStore } from "#lib/store";
import InterestPicker from "./InterestPicker";
import "./InterestsEditor.css";

interface Props {
  /** Called after a successful save (the signup step moves on). */
  onSaved?: () => void;
  saveLabel?: string;
  /** Extra actions next to Save (the signup step's Skip). */
  children?: React.ReactNode;
}

/** Edit profile → Interests: pick, choose public or private for each, then save. */
export default function InterestsEditor({ onSaved, saveLabel, children }: Props) {
  useStore();
  useLanguage();
  const data = backend().interests;
  const [draft, setDraft] = useState<OwnInterest[]>(() => ownInterests(demo.me));
  const [state, setState] = useState<{ busy: boolean; note: string; error: boolean }>({ busy: false, note: "", error: false });
  // Saving replaces the whole stored list, so nothing can be changed or saved before it is here.
  const [ready, setReady] = useState(() => !backend().filterDetails);
  useEffect(() => {
    let open = true;
    void backend().filterDetails?.load().then(() => {
      if (!open) return;
      setDraft(ownInterests(demo.me));
      setReady(true);
    }, (error) => { if (open) setState({ busy: false, note: friendlyError(error, t("common.errorGeneric")), error: true }); });
    return () => { open = false; };
  }, []);
  if (!data) return null;
  async function save() {
    setState({ busy: true, note: t("interests.saving"), error: false });
    try {
      await data!.save(draft);
      setState({ busy: false, note: t("interests.saved"), error: false });
      onSaved?.();
    } catch (error) {
      setState({ busy: false, note: friendlyError(error as Error), error: true });
    }
  }
  return (
    <section className="interests-editor" aria-labelledby="interests-editor-title" data-component="InterestsEditor">
      <h3 id="interests-editor-title">{t("interests.title")}</h3>
      <fieldset className="ie-fields" disabled={!ready}>
        <InterestPicker value={draft} onChange={(next) => { setDraft(next); setState({ busy: false, note: "", error: false }); }}
          allowPublic={data.publicAllowed()} checkTag={(tag, visibility) => data.check(tag, visibility)} />
      </fieldset>
      <p role={state.error ? "alert" : "status"} className={["ie-note", state.error ? "error" : ""].filter(Boolean).join(" ")}>{state.note || (ready ? "" : t("common.loading"))}</p>
      <div className="ie-actions">
        {children}
        <button type="button" className="button primary" disabled={state.busy || !ready} onClick={() => void save()}>{saveLabel ?? t("interests.save")}</button>
      </div>
    </section>
  );
}
