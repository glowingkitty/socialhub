import { useEffect, useRef, type ReactNode } from "react";
import { filterPanelId, floating, setSort, sortOf } from "#lib/floating";
import { DEFAULT_SORT, SORTS, type ListSection, type ListSort } from "#lib/list-groups";
import { demo, ui, saveDemo } from "#lib/demo";
import { useStore } from "#lib/store";
import type { Section } from "#lib/types";
import "./FilterPanel.css";

interface Props {
  section: Section;
  active?: boolean;
  /** How many filters are active: shown as a number on the filter button (else a dot). */
  activeCount?: number;
  count?: number;
  onReset: () => void;
  children: ReactNode;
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
export default function FilterPanel({ section, active = false, activeCount, count, onReset, children, local }: Props) {
  useStore();
  const label = section === "spaces" ? "communities" : section;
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

  return (
    <div
      id={id}
      ref={panel}
      popover="auto"
      data-profile-search={!!local || undefined}
      onKeyDown={(event) => {
        if (event.key !== "Escape") return;
        event.preventDefault();
        event.stopPropagation();
        search("");
        panel.current?.hidePopover();
      }}
      role="dialog"
      aria-label={`Filter ${label}`}
      className="filter-panel"
      onToggle={(event) => {
        const expanded = event.currentTarget.matches(":popover-open");
        floating.filters[id] = { active, open: expanded, count: activeCount };
        if (expanded) event.currentTarget.querySelector<HTMLInputElement>(".filter-search input")?.focus({ preventScroll: true });
      }}
    >
      <header className="filter-panel-header">
        <h2>Filter {label}</h2>
        <button aria-label="Close filters" onClick={() => panel.current?.hidePopover()}>×</button>
      </header>
      <label className="filter-search">
        Search {label}
        <input
          type="text"
          aria-label={`Search ${label}`}
          placeholder={`Search ${label}…`}
          value={local?.query ?? ui.search}
          onChange={(event) => search(event.currentTarget.value)}
        />
      </label>
      {(local?.query ?? ui.search).trim() && count !== undefined ? (
        <p role="status">{count ? `${count} ${count === 1 ? "result" : "results"}` : "No results"}</p>
      ) : null}
      {sorts ? (
        <fieldset className="filter-sort">
          <legend>Sort</legend>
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
                <span>{option.label}</span>
              </label>
            ))}
          </div>
        </fieldset>
      ) : null}
      <div className="filter-panel-options">{children}</div>
      <footer className="filter-panel-footer">
        <button className="button outline" onClick={() => { search(""); if (sorts) changeSort(DEFAULT_SORT); onReset(); }}>Reset filters</button>
        <button className="button primary" onClick={() => panel.current?.hidePopover()}>Show results</button>
      </footer>
    </div>
  );
}
