import { useState } from "react";
import { localMeetingInput, meetingPrecision, type MeetingPrecision } from "#lib/meeting-date";
import { t, useLanguage } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";

/** Month names in the UI language (built at render time, so a language switch updates them). */
const monthNames = () => Array.from({ length: 12 }, (_, index) => formatDate(new Date(2000, index, 1), { month: "long" }));

export default function MeetingDateInput({ value, onChange }: { value?: string; onChange: (value?: string) => void }) {
  useLanguage();
  const months = monthNames();
  const [precision, setPrecision] = useState(meetingPrecision(value));
  const [year, setYear] = useState(value?.slice(0, 4) ?? "");
  const [month, setMonth] = useState(value?.slice(5, 7) ?? "");
  function updatePartial(next: MeetingPrecision, y: string, m: string) {
    onChange(/^\d{4}$/.test(y) && Number(y) > 0
      ? next === "month" ? m ? `${y}-${m}` : undefined : y
      : undefined);
  }

  return <div className="meeting-date-fields" role="group" aria-label={t("places.whenMet")}>
    <label>
      <span>{t("places.whenMet")}</span>
      <select value={precision} onChange={(event) => {
        const next = event.currentTarget.value as MeetingPrecision;
        setPrecision(next);
        if (next === "unset" || next === "exact") onChange(undefined);
        else updatePartial(next, year, month);
      }}>
        <option value="unset">{t("places.precisionChoose")}</option>
        <option value="year">{t("places.precisionYear")}</option>
        <option value="month">{t("places.precisionMonth")}</option>
        <option value="exact">{t("places.dateAndTime")}</option>
      </select>
    </label>
    {precision === "year" || precision === "month" ? <label>
      <span>{t("places.year")}</span>
      <input inputMode="numeric" pattern="[0-9]{4}" maxLength={4} value={year} onChange={(event) => {
        const next = event.currentTarget.value.replace(/\D/g, "");
        setYear(next);
        updatePartial(precision, next, month);
      }} />
    </label> : null}
    {precision === "month" ? <label>
      <span>{t("places.month")}</span>
      <select value={month} onChange={(event) => {
        const next = event.currentTarget.value;
        setMonth(next);
        updatePartial(precision, year, next);
      }}>
        <option value="">{t("places.chooseMonth")}</option>
        {months.map((label, index) => <option key={label} value={String(index + 1).padStart(2, "0")}>{label}</option>)}
      </select>
    </label> : null}
    {precision === "exact" ? <label>
      <span>{t("places.dateAndTime")}</span>
      <input type="datetime-local" value={meetingPrecision(value) === "exact" ? localMeetingInput(value) : ""} onChange={(event) => {
        const date = event.currentTarget.value;
        if (date) {
          setYear(date.slice(0, 4));
          setMonth(date.slice(5, 7));
        }
        onChange(date ? new Date(date).toISOString() : undefined);
      }} />
    </label> : null}
  </div>;
}
