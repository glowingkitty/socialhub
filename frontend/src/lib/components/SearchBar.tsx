import { useEffect, useRef, type Ref } from "react";
import { floating } from "#lib/floating";
import { t } from "#lib/i18n";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import "./SearchBar.css";

interface Props {
  /** What is searched ("Search people"). */
  label: string;
  value: string;
  onChange: (value: string) => void;
  /** x: clears the search and closes the row. */
  onClose: () => void;
  /** Enter or the keyboard's search key: closes the row and keeps the search. */
  onDone: () => void;
  /** The section's filter panel; without it there is no filter button. */
  filterId?: string;
  /** Said aloud while typing. */
  results?: number;
  inputRef?: Ref<HTMLInputElement>;
}

/**
 * The refined design's search (docs/ui/refined, `R2Search`, `PadSearch`, `MacSearch`): close, the
 * field and the filters in one row at the bottom, above the on-screen keyboard.
 */
export default function SearchBar({ label, value, onChange, onClose, onDone, filterId, results, inputRef }: Props) {
  const bar = useRef<HTMLDivElement>(null);
  // Phones lay the keyboard over the page: the visual viewport says how much it covers.
  useEffect(() => {
    const view = window.visualViewport;
    if (!view) return;
    const place = () => bar.current?.style.setProperty("--keyboard", `${view.scale > 1.01 ? 0 : Math.max(0, Math.round(window.innerHeight - view.height - view.offsetTop))}px`);
    place();
    view.addEventListener("resize", place);
    view.addEventListener("scroll", place);
    return () => { view.removeEventListener("resize", place); view.removeEventListener("scroll", place); };
  }, []);
  const filter = filterId ? floating.filters[filterId] : undefined;
  return <div ref={bar} className="search-bar" role="search" data-component="SearchBar">
    <RoundButton icon="x" label={t("a11y.closeSearch")} size={52} iconSize={24} onClick={onClose} />
    <label className="search-bar-field">
      <Lucide name="search" size={20} />
      <input ref={inputRef} type="search" aria-label={label} placeholder={label} value={value} autoComplete="off" enterKeyHint="search"
        onChange={(event) => onChange(event.currentTarget.value)}
        onKeyDown={(event) => { if (event.key === "Enter" && !event.nativeEvent.isComposing) { event.preventDefault(); onDone(); } }} />
    </label>
    {filterId ? <RoundButton icon="funnel" label={t("a11y.searchAndFilter")} size={52} iconSize={24} className="search-bar-filter" data-active={filter?.active || undefined}
      aria-haspopup="dialog" aria-expanded={!!filter?.open} aria-controls={filterId} popoverTarget={filterId}
      aria-description={filter?.count ? t("a11y.activeFilters", { count: filter.count }) : undefined} /> : null}
    <p className="sr-only" role="status">{value.trim() && results !== undefined ? results ? t("shell.resultCount", { count: results }) : t("shell.noResults") : ""}</p>
  </div>;
}
