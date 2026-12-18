/** A birthday for an imported contact: month, day and an optional year (private to you). */
import { validDay, type BirthdayDay } from "#lib/birthdays";
import { t } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";

export default function BirthdayInput({ value, onChange }: { value: BirthdayDay | null | undefined; onChange: (next: BirthdayDay | null) => void }) {
  const set = (m: number | undefined, d: number | undefined, y: number | undefined) => {
    if (!m && !d) { onChange(null); return; }
    const next: BirthdayDay = { m: m || 1, d: d || 1, ...(y ? { y } : {}) };
    // An impossible combination (30 Feb) is not stored; the form keeps the last good value.
    if (validDay(next)) onChange(next);
  };
  return (
    <div className="phone-field birthday-input" role="group" aria-label={t("addContact.birthdayLabel")} data-component="BirthdayInput">
      <select aria-label={t("addContact.birthdayMonth")} value={value?.m ?? ""} onChange={(e) => set(Number(e.currentTarget.value) || undefined, value?.d, value?.y)}>
        <option value="">{t("addContact.birthdayLabel")}</option>
        {Array.from({ length: 12 }, (_, i) => <option key={i} value={i + 1}>{formatDate(new Date(2001, i, 1), { month: "long" })}</option>)}
      </select>
      <select aria-label={t("addContact.birthdayDay")} value={value?.d ?? ""} onChange={(e) => set(value?.m, Number(e.currentTarget.value) || undefined, value?.y)}>
        <option value="">{t("addContact.birthdayDayOption")}</option>
        {Array.from({ length: 31 }, (_, i) => <option key={i} value={i + 1}>{i + 1}</option>)}
      </select>
      <input type="number" aria-label={t("addContact.birthdayYear")} placeholder={t("addContact.birthdayYearOption")} min={1900} max={new Date().getFullYear()} inputMode="numeric"
        defaultValue={value?.y ?? ""} onBlur={(e) => set(value?.m, value?.d, Number(e.currentTarget.value) || undefined)} />
    </div>
  );
}
