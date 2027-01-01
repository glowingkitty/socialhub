import { useEffect, useRef, type ReactNode } from "react";
import { filterPanelId, floating, setSort, sortOf } from "#lib/floating";
import { DEFAULT_SORT, SORTS, type ListSection, type ListSort } from "#lib/list-groups";
import { demo, ui, saveDemo } from "#lib/demo";
import { useStore } from "#lib/store";
import type { Section } from "#lib/types";
import "./FilterPanel.css";
import { REFINED } from "#lib/refined";
import ChoicePills from "./ChoicePills";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import { MainButton } from "./ActionRow";
import { FilterRow } from "./FilterParts";
import { t, type MessageKey as AnyMessageKey, type MessageParams } from "#lib/i18n";
/** A message key without placeholders. */
type MessageKey = { [K in AnyMessageKey]: MessageParams[K] extends undefined ? K : never }[AnyMessageKey];

const FILTER_KEYS: Record<Section, MessageKey> = {
  home: "home.filter", people: "shell.filterPeople", posts: "shell.filterPosts", events: "shell.filterEvents", spaces: "shell.filterSpaces",
  chats: "shell.filterChats", add_contact: "shell.filterAddContact", profile: "shell.filterProfile",
};
const SEARCH_KEYS: Record<Section, MessageKey> = {
  home: "home.search", people: "shell.searchPeople", posts: "shell.searchPosts", events: "shell.searchEvents", spaces: "shell.searchSpaces",
  chats: "shell.searchChats", add_contact: "shell.searchAddContact", profile: "shell.searchProfile",
};

interface Props {
  section: Section;
  active?: boolean;
  /** How many filters are active: shown as a number on the filter button (else a dot). */
  activeCount?: number;
  count?: number;
  onReset: () => void;
  children: ReactNode;
  /** Refined design: the main button's words ("Show 24 people"); else "Show results". */
  showLabel?: string;
  /** Refined design: a page of the sheet in place of the filters (all interests), with Back and Done. */
  page?: { title: string; content: ReactNode } | null;
  onBack?: () => void;
  /** The section's own filters show the sort order themselves. */
  ownSort?: boolean;
  local?: {
    id: string;
    query: string;
    onSearch: (query: string) => void;
    sort: ListSort;
    onSort: (sort: ListSort) => void;
  };
}

/**
 * A section's search and filter popover. Its round button lives in the app shell (always
 * mounted, so switching tabs never makes it flicker) and targets this panel by id.
 */
export default function FilterPanel({ section, active = false, activeCount, count, onReset, children, local, showLabel, page, onBack, ownSort }: Props) {
  useStore();
  const id = local?.id ?? filterPanelId(section);
  const panel = useRef<HTMLDivElement>(null);
  // Map sections also sort their list here; a non-default sort counts as a filter.
  const sorts = section in SORTS ? SORTS[section as ListSection] : null;
  const sort = local?.sort ?? (sorts ? sortOf(section as ListSection) : DEFAULT_SORT);
  const changeSort = local?.onSort ?? ((value: ListSort) => setSort(section as ListSection, value));
  active = active || sort !== DEFAULT_SORT;

  useEffect(() => {
    if (!local && count !== undefined) floating.resultCounts[section] = count;
  }, [section, local, count]);

  useEffect(() => {
    const current = floating.filters[id];
    if (!current || current.active !== active || current.count !== activeCount)
      floating.filters[id] = { active, open: current?.open ?? false, count: activeCount };
  }, [id, active, activeCount]);

  useEffect(() => () => { delete floating.filters[id]; }, [id]);

  function search(value: string) {
    if (local) {
      local.onSearch(value);
      return;
    }
    ui.search = value;
    demo.sectionQueries[section] = value;
    saveDemo();
  }

  const close = () => panel.current?.hidePopover();
  const reset = () => { if (!REFINED || local) search(""); if (sorts) changeSort(DEFAULT_SORT); onReset(); };
  function refined() {
    return <>
      <header className="filter-sheet-header">
        {page ? <button type="button" onClick={onBack}><Lucide name="chevron-left" size={20} stroke={2.4} />{t("common.back")}</button>
        : <button type="button" onClick={reset}><Lucide name="rotate-ccw" size={18} />{t("people.filterReset")}</button>}
        <h2>{page?.title ?? t("people.filterTitle")}</h2>
        <RoundButton icon="x" label={t("shell.closeFilters")} size={40} iconSize={20} onClick={close} />
      </header>
      <div className="filter-sheet-content" key={page ? page.title : ""}>
        {page ? page.content : <>
          {local ? <label className="filter-options-search"><Lucide name="search" size={20} />
            <input type="search" aria-label={t(SEARCH_KEYS[section])} placeholder={t(SEARCH_KEYS[section])} value={local.query} onChange={(event) => search(event.currentTarget.value)} />
          </label> : null}
          {children}
          {sorts && !ownSort ? <FilterRow icon="arrow-up-down" title={t("shell.sort")}>
            <ChoicePills single label={t("shell.sort")} choices={sorts.map((option) => ({ id: option.id, label: t(option.labelKey) }))} selected={[sort]} onChange={([value]) => changeSort(value as ListSort)} />
          </FilterRow> : null}
        </>}
      </div>
      <MainButton icon="check" label={page ? t("common.done") : showLabel ?? t("shell.showResults")} onClick={page ? onBack : close} />
    </>;
  }

  return (
    <div
      id={id}
      ref={panel}
      popover="auto"
      data-section={section}
      data-profile-search={!!local || undefined}
      onKeyDown={(event) => {
        if (event.key === "Escape" && page && !event.defaultPrevented) {
          event.preventDefault();
          event.stopPropagation();
          onBack?.();
          return;
        }
        if (event.key !== "Escape" || (event.target instanceof Element && event.target.closest("dialog"))) return;
        event.preventDefault();
        event.stopPropagation();
        // Refined: the search has its own bar, so closing the filters keeps it.
        if (!REFINED || local) search("");
        panel.current?.hidePopover();
      }}
      role="dialog"
      aria-label={t(FILTER_KEYS[section])}
      className="filter-panel"
      onToggle={(event) => {
        const expanded = event.currentTarget.matches(":popover-open");
        floating.filters[id] = { active, open: expanded, count: activeCount };
        if (!expanded) onBack?.();
        if (!REFINED && expanded && (section !== "people" || matchMedia("(pointer: fine)").matches)) event.currentTarget.querySelector<HTMLInputElement>(".filter-search input")?.focus({ preventScroll: true });
      }}
    >
      {REFINED ? refined() : <>
      <header className="filter-panel-header">
        <h2>{t(FILTER_KEYS[section])}</h2>
        <button aria-label={t("shell.closeFilters")} onClick={() => panel.current?.hidePopover()}>×</button>
      </header>
      <div className="filter-panel-options">
      <label className="filter-search">
        {t(SEARCH_KEYS[section])}
        <input
          type="text"
          aria-label={t(SEARCH_KEYS[section])}
          // i18n-ignore: the translated search label plus an ellipsis
          placeholder={`${t(SEARCH_KEYS[section])}…`}
          value={local?.query ?? ui.search}
          onChange={(event) => search(event.currentTarget.value)}
        />
      </label>
      {(local?.query ?? ui.search).trim() && count !== undefined ? (
        <p role="status">{count ? t("shell.resultCount", { count }) : t("shell.noResults")}</p>
      ) : null}
      {sorts && section === "people" ? (
        <label className="filter-search">
          {t("shell.sort")}
          <select value={sort} onChange={(event) => changeSort(event.currentTarget.value as ListSort)}>
            {sorts.map((option) => <option key={option.id} value={option.id}>{t(option.labelKey)}</option>)}
          </select>
        </label>
      ) : sorts ? (
        <fieldset className="filter-sort">
          <legend>{t("shell.sort")}</legend>
          <div className="filter-sort-options">
            {sorts.map((option) => (
              <label key={option.id} className="filter-sort-option">
                <input
                  type="radio"
                  name={`${id}-sort`}
                  value={option.id}
                  checked={sort === option.id}
                  onChange={() => changeSort(option.id)}
                />
                <span>{t(option.labelKey)}</span>
              </label>
            ))}
          </div>
        </fieldset>
      ) : null}
      {children}
      </div>
      <footer className="filter-panel-footer">
        <button className="button outline" onClick={reset}>{t("shell.resetFilters")}</button>
        <button className="button primary" onClick={() => panel.current?.hidePopover()}>{t("shell.showResults")}</button>
      </footer>
      </>}
    </div>
  );
}
