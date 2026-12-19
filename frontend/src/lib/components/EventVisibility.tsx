/**
 * About me → "Who sees which events I'm going to or interested in": Only me / People I've met /
 * Close friends (default People I've met). End-to-end encrypted, shared only with that audience
 * inside their encrypted card. Native: EventVisibilityView.swift.
 */
import { useEffect, useState } from "react";
import { loadEventAudience, saveEventAudience } from "#lib/event-audience";
import { EVENT_AUDIENCES, DEFAULT_EVENT_AUDIENCE, type EventAudience } from "#lib/event-people";
import { t } from "#lib/i18n";

const LABELS = { nobody: "events.visibilityNobody", met: "events.visibilityMet", close: "events.visibilityClose" } as const;

export default function EventVisibility() {
  const [audience, setAudience] = useState<EventAudience>(DEFAULT_EVENT_AUDIENCE);
  const [error, setError] = useState("");
  useEffect(() => { void loadEventAudience().then(setAudience, () => undefined); }, []);
  const heading = t("events.visibilityHeading");
  return (
    <section className="own-about-group sc-profilepage panel stack own-birthday" aria-label={heading} data-component="EventVisibility">
      <h2>{heading}</h2>
      <select aria-label={heading} value={audience} onChange={(e) => {
        setError("");
        saveEventAudience(e.currentTarget.value as EventAudience).then(setAudience, () => setError(t("events.visibilitySaveFailed")));
      }}>
        {EVENT_AUDIENCES.map((a) => <option key={a} value={a}>{t(LABELS[a])}</option>)}
      </select>
      <p className="note">{t("events.visibilityNote")}</p>
      <p className="own-about-username" role={error ? "alert" : "status"}>{error}</p>
    </section>
  );
}
