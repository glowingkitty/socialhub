import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";
import Lucide, { type LucideName } from "./Lucide";
import "./FormSheet.css";

/** Parts of the refined create and edit sheets (docs/ui/refined, `PhEvNew`, `PhEvWhen`, `PhSpNew`). */

/** A row that opens a further page of the sheet: picture or icon, title, small line, pencil. */
export function SheetRow({ picture, icon, title, note, end = "pencil", selected, onClick, label, disabled }: { picture?: ReactNode; icon?: LucideName; title: ReactNode; note?: ReactNode; end?: LucideName | null; selected?: boolean; onClick: () => void; label?: string; disabled?: boolean }) {
  return <button type="button" className={selected ? "sheet-row on" : "sheet-row"} aria-pressed={selected} aria-label={label} disabled={disabled} onClick={onClick}>
    <span className={picture ? "sheet-row-picture" : "sheet-row-picture icon"} aria-hidden="true">{picture ?? <Lucide name={icon!} size={26} />}</span>
    <span className="sheet-row-text"><strong>{title}</strong>{note ? <small>{note}</small> : null}</span>
    {end ? <Lucide name={selected ? "check" : end} size={selected ? 24 : 20} /> : selected ? <Lucide name="check" size={24} stroke={2.6} /> : null}
  </button>;
}

export function SheetToggle({ icon, children, checked, onChange, note, disabled }: { icon: LucideName; children: ReactNode; checked: boolean; onChange: (on: boolean) => void; note?: ReactNode; disabled?: boolean }) {
  return <label className="sheet-toggle"><Lucide name={icon} size={20} /><span>{children}{note ? <small>{note}</small> : null}</span>
    <input type="checkbox" role="switch" checked={checked} disabled={disabled} onChange={(event) => onChange(event.currentTarget.checked)} /></label>;
}

/** Round icon buttons for the optional things; `on` marks the ones in use. */
export function SheetIcon({ icon, label, on, count, onClick }: { icon: LucideName; label: string; on?: boolean; count?: number; onClick: () => void }) {
  return <button type="button" className={on ? "sheet-icon on" : "sheet-icon"} title={label} aria-label={count ? [label, count].join(", ") : label} onClick={onClick}>
    <Lucide name={icon} size={20} />{count ? <span aria-hidden="true">{count}</span> : null}
  </button>;
}

const pad = (value: number) => String(value).padStart(2, "0");
const iso = (year: number, month: number, day: number) => `${year}-${pad(month + 1)}-${pad(day)}`;

/** One month, Monday first. `from` to `to` are filled; both are YYYY-MM-DD. */
export function MonthCalendar({ month, onMonth, from, to, onPick }: { month: string; onMonth: (month: string) => void; from: string; to: string; onPick: (day: string) => void }) {
  const [year, index] = [Number(month.slice(0, 4)), Number(month.slice(5, 7)) - 1];
  const days = new Date(year, index + 1, 0).getDate();
  const blank = (new Date(year, index, 1).getDay() + 6) % 7;
  const move = (step: number) => { const next = new Date(year, index + step, 1); onMonth(iso(next.getFullYear(), next.getMonth(), 1).slice(0, 7)); };
  const name = formatDate(new Date(year, index, 1), { month: "long", ...(year === new Date().getFullYear() ? {} : { year: "numeric" }) });
  return <div className="month-calendar" role="group" aria-label={name}>
    <div className="month-calendar-head">
      <button type="button" aria-label={t("events.previousMonth")} onClick={() => move(-1)}><Lucide name="chevron-left" size={20} /></button>
      <strong aria-live="polite">{name}</strong>
      <button type="button" aria-label={t("events.nextMonth")} onClick={() => move(1)}><Lucide name="chevron-right" size={20} /></button>
    </div>
    <div className="month-calendar-days">
      {Array.from({ length: 7 }, (_, day) => <span key={day} aria-hidden="true">{formatDate(new Date(2024, 0, 1 + day), { weekday: "narrow" })}</span>)}
      {Array.from({ length: days }, (_, offset) => {
        const day = iso(year, index, offset + 1);
        const on = day >= from && day <= to;
        return <button type="button" key={day} style={offset ? undefined : { gridColumnStart: blank + 1 }} className={on ? "on" : undefined} aria-pressed={on}
          aria-label={formatDate(new Date(year, index, offset + 1), { weekday: "long", day: "numeric", month: "long" })} onClick={() => onPick(day)}>{offset + 1}</button>;
      })}
    </div>
  </div>;
}
