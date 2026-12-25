/**
 * What goes into the refined design's filter sheet (docs/ui/refined, `PhFiltPeople`, `PhFiltEvents`,
 * `PhFiltSpaces`): a titled row, sliders, and the grouped list whose rows open a page of the same
 * sheet (`FilterPanel page`). Choices in one line are ChoicePills.
 */
import { useId, useState, type ReactNode } from "react";
import { foldSearch } from "#lib/search-text";
import { t } from "#lib/i18n";
import Lucide, { type LucideName } from "./Lucide";
import "./FilterParts.css";

interface HeadingProps {
  icon: LucideName;
  title: string;
  /** What is chosen now ("25 km"). */
  value?: ReactNode;
  /** Opens the full list; the value then ends in a chevron. */
  onOpen?: () => void;
  children?: ReactNode;
}

/** One filter: its icon, name and value, and the control below. */
export function FilterRow({ icon, title, value, onOpen, children }: HeadingProps) {
  const id = useId();
  const head = <><Lucide name={icon} size={20} /><span id={id} className="filter-row-title">{title}</span>
    {value !== undefined ? <span className="filter-row-value">{value}{onOpen ? <Lucide name="chevron-right" size={18} /> : null}</span> : null}</>;
  return <section className="filter-row-block" aria-labelledby={id} data-component="FilterParts">
    {onOpen ? <button type="button" className="filter-row-head" onClick={onOpen}>{head}</button> : <div className="filter-row-head">{head}</div>}
    {children}
  </section>;
}

interface SliderProps {
  min: number;
  max: number;
  step?: number;
  /** One handle, or two for a range. */
  values: [number] | [number, number];
  /** A name for each handle, and what it says out loud ("25 km"). */
  labels: string[];
  valueText?: (value: number) => string;
  onChange: (values: number[]) => void;
}

/** One or two handles on a track. Real range inputs, so arrow keys, Home and End work. */
export function FilterSlider({ min, max, step = 1, values, labels, valueText, onChange }: SliderProps) {
  const part = (value: number) => ((value - min) / (max - min)) * 100;
  const range = values.length === 2;
  return <div className="filter-slider" data-range={range || undefined} data-component="FilterParts"
    style={{ "--from": range ? part(values[0]) : 0, "--to": part(values[values.length - 1]) } as React.CSSProperties}>
    {values.map((value, index) => <input key={index} type="range" min={min} max={max} step={step} value={value} aria-label={labels[index]}
      aria-valuetext={valueText?.(value)}
      // At the far end the lower handle must stay reachable above the upper one.
      style={range && index === 0 && part(value) > 50 ? { zIndex: 2 } : undefined}
      onChange={(event) => {
        const next = Number(event.currentTarget.value);
        if (!range) return onChange([next]);
        onChange(index === 0 ? [Math.min(next, values[1]!), values[1]!] : [values[0], Math.max(next, values[0])]);
      }} />)}
  </div>;
}

/** Rows in one rounded group. */
export function FilterList({ children }: { children: ReactNode }) {
  return <div className="filter-list" data-component="FilterParts">{children}</div>;
}
/** "Gender, Any ›": opens a page of the sheet. */
export function FilterListRow({ icon, title, value, onOpen }: { icon: LucideName; title: string; value?: string; onOpen: () => void }) {
  return <button type="button" className="filter-list-row" onClick={onOpen}>
    <Lucide name={icon} size={20} /><span className="filter-list-title">{title}</span>
    {value ? <span className="filter-list-value">{value}</span> : null}<Lucide name="chevron-right" size={18} />
  </button>;
}

/** An on/off row: the switch stands at the end, so both states show. Drawn like SheetToggle (FormSheet). */
export function FilterSwitch({ icon, title, checked, onChange }: { icon: LucideName; title: string; checked: boolean; onChange: (on: boolean) => void }) {
  return <label className="filter-list-row filter-switch"><Lucide name={icon} size={20} /><span className="filter-list-title">{title}</span>
    <input type="checkbox" role="switch" checked={checked} onChange={(event) => onChange(event.currentTarget.checked)} /></label>;
}

export interface FilterOption { id: string; label: string; icon?: LucideName; hint?: string }
interface OptionsProps {
  label: string;
  options: FilterOption[];
  selected: string[];
  single?: boolean;
  /** Placeholder of a search field above the list. */
  search?: string;
  onChange: (selected: string[]) => void;
}

/** A page of the sheet: one row per choice, a check on the chosen ones. */
export function FilterOptions({ label, options, selected, single = false, search, onChange }: OptionsProps) {
  const [query, setQuery] = useState("");
  const name = useId();
  const needle = foldSearch(query.trim());
  const shown = needle ? options.filter((option) => foldSearch(option.label).includes(needle)) : options;
  return <>
    {search ? <label className="filter-options-search"><Lucide name="search" size={20} />
      <input type="search" value={query} placeholder={search} aria-label={search} autoComplete="off" onChange={(event) => setQuery(event.currentTarget.value)} /></label> : null}
    {shown.length ? <div className="filter-list filter-options" role={single ? "radiogroup" : "group"} aria-label={label} data-component="FilterParts">
      {shown.map((option) => {
        const on = selected.includes(option.id);
        return <label key={option.id} className="filter-list-row" data-option={option.id}>
          <input type={single ? "radio" : "checkbox"} name={single ? name : undefined} checked={on}
            onChange={() => onChange(single ? [option.id] : on ? selected.filter((id) => id !== option.id) : [...selected, option.id])} />
          {option.icon ? <Lucide name={option.icon} size={20} /> : null}
          <span className="filter-list-title">{option.label}{option.hint ? <span className="sr-only">{option.hint}</span> : null}</span>
          {on ? <Lucide name="check" size={20} stroke={2.6} /> : null}
        </label>;
      })}
    </div> : <p className="filter-options-none" role="status">{t("shell.noResults")}</p>}
  </>;
}
