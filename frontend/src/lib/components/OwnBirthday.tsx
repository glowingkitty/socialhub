/**
 * About me → Birthday (docs/specs/birthdays.md): day and month, "Show my age / year" as a separate
 * opt-in, and who sees it (Nobody / Close friends / People I've met; default Close friends).
 * End-to-end encrypted: only the chosen people get it, inside their encrypted card. The
 * "Birthday reminders" switch lives in Settings → Notifications. Native: OwnBirthdayView.swift.
 */
import { useEffect, useState } from "react";
import { AUDIENCE_KEYS, DEFAULT_OWN_BIRTHDAY, validDay, type BirthdayAudience, type OwnBirthday as Own } from "#lib/birthdays";
import { t } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";
import { loadOwnBirthday, saveOwnBirthday } from "#lib/own-birthday";

export default function OwnBirthday() {
  const [own, setOwn] = useState<Own>(DEFAULT_OWN_BIRTHDAY);
  const [error, setError] = useState("");
  const [loaded, setLoaded] = useState(false);
  useEffect(() => { void loadOwnBirthday().then((value) => { setOwn(value); setLoaded(true); }, () => setLoaded(true)); }, []);

  async function save(change: Partial<Own>) {
    setError("");
    try { setOwn(await saveOwnBirthday(change)); } catch (e) { setError(e instanceof Error ? e.message : t("profile.birthdaySaveFailed")); }
  }
  const day = own.day;
  const setDay = (part: { m?: number; d?: number; y?: number | null }) => {
    const year = part.y === null ? undefined : (part.y ?? day?.y);
    const next = { m: part.m ?? day?.m ?? 1, d: part.d ?? day?.d ?? 1, ...(year !== undefined ? { y: year } : {}) };
    if (!validDay(next)) { setError(t("profile.birthdayInvalid")); return; }
    void save({ day: next });
  };
  const heading = t("profile.birthdayHeading");

  return (
    <section className="own-about-group sc-profilepage panel stack own-birthday" aria-label={heading} data-component="OwnBirthday">
      <h2>{heading}</h2>
      <div className="own-birthday-row">
        <label>{t("profile.birthdayMonthOption")}
          <select aria-label={t("profile.birthdayMonth")} disabled={!loaded} value={day?.m ?? ""} onChange={(e) => setDay({ m: Number(e.currentTarget.value) })}>
            <option value="" disabled>{t("profile.birthdayMonthOption")}</option>
            {Array.from({ length: 12 }, (_, i) => <option key={i} value={i + 1}>{formatDate(new Date(2001, i, 1), { month: "long" })}</option>)}
          </select>
        </label>
        <label>{t("profile.birthdayDayOption")}
          <select aria-label={t("profile.birthdayDay")} disabled={!loaded} value={day?.d ?? ""} onChange={(e) => setDay({ d: Number(e.currentTarget.value) })}>
            <option value="" disabled>{t("profile.birthdayDayOption")}</option>
            {Array.from({ length: 31 }, (_, i) => <option key={i} value={i + 1}>{i + 1}</option>)}
          </select>
        </label>
        {day ? <button type="button" className="button" onClick={() => void save({ day: null, show_year: false })}>{t("profile.birthdayRemove")}</button> : null}
      </div>
      {day ? (
        <>
          <label className="own-birthday-check">
            <input type="checkbox" checked={own.show_year} onChange={(e) => void save({ show_year: e.currentTarget.checked })} />
            {t("profile.birthdayShowYear")}
          </label>
          {own.show_year || day.y !== undefined ? (
            <label>{t("profile.birthdayYear")}
              <input type="number" aria-label={t("profile.birthdayYear")} inputMode="numeric" min={1900} max={new Date().getFullYear()} defaultValue={day.y ?? ""}
                onBlur={(e) => { const v = e.currentTarget.value; setDay({ y: v ? Number(v) : null }); }} />
            </label>
          ) : null}
        </>
      ) : null}
      <label>{t("profile.birthdayWho")}
        <select aria-label={t("profile.birthdayWho")} value={own.audience} onChange={(e) => void save({ audience: e.currentTarget.value as BirthdayAudience })}>
          {(Object.keys(AUDIENCE_KEYS) as BirthdayAudience[]).map((a) => <option key={a} value={a}>{t(AUDIENCE_KEYS[a])}</option>)}
        </select>
      </label>
      <p className="note">{t("profile.birthdayNote")}</p>
      <p className="own-about-username" role={error ? "alert" : "status"}>{error}</p>
    </section>
  );
}

/** Settings → Notifications and reminders: the "Birthday reminders" switch (on by default, synced). */
export function BirthdayReminderSetting() {
  const [on, setOn] = useState(true);
  const [error, setError] = useState("");
  useEffect(() => { void loadOwnBirthday().then((value) => setOn(value.reminders), () => undefined); }, []);
  return (
    <div className="own-birthday" data-component="OwnBirthday">
      <label className="own-birthday-check">
        <input type="checkbox" role="switch" checked={on} onChange={(e) => {
          const next = e.currentTarget.checked;
          setError("");
          void saveOwnBirthday({ reminders: next }).then((value) => setOn(value.reminders), (err: Error) => setError(err.message));
        }} />
        {t("notifications.birthdayRemindersTitle")}
      </label>
      <p className="note">{t("notifications.birthdayRemindersNote")} <span role={error ? "alert" : undefined}>{error}</span></p>
    </div>
  );
}
