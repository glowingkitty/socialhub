import { useEffect, useRef, type ReactNode } from "react";
import { filterPanelId, floating, setSort, sortOf } from "#lib/floating";
import { DEFAULT_SORT, SORTS, type ListSection } from "#lib/list-groups";
import { demo, ui, saveDemo } from "#lib/demo";
import { useStore } from "#lib/store";
import type { Section } from "#lib/types";
import "./FilterPanel.css";

interface Props {
  section: Section;
  active?: boolean;
  onReset: () => void;
  children: ReactNode;
}

/**
 * A section's search and filter popover. Its round button lives in the app shell (always
 * mounted, so switching tabs never makes it flicker) and targets this panel by id.
 */
export default function FilterPanel({ section, active = false, onReset, children }: Props) {
  useStore();
  const id = filterPanelId(section);
  const panel = useRef<HTMLDivElement>(null);
  // Map sections also sort their list here; a non-default sort counts as a filter.
  const sorts = section in SORTS ? SORTS[section as ListSection] : null;
  const sort = sorts ? sortOf(section as ListSection) : DEFAULT_SORT;
  active = active || sort !== DEFAULT_SORT;

  useEffect(() => {
    const current = floating.filters[section];
    if (!current || current.active !== active) floating.filters[section] = { active, open: current?.open ?? false };
  }, [section, active]);

  function search(value: string) {
    ui.search = value;
    demo.sectionQueries[section] = value;
    saveDemo();
  }

  return (
    <div
      id={id}
      ref={panel}
      popover="auto"
      role="dialog"
      aria-label={`Filter ${section}`}
      className="filter-panel"
      onToggle={(event) => {
        const expanded = event.currentTarget.matches(":popover-open");
        floating.filters[section] = { active, open: expanded };
        if (expanded) event.currentTarget.querySelector<HTMLButtonElement>(".filter-panel-header button")?.focus({ preventScroll: true });
      }}
    >
      <header className="filter-panel-header">
        <h2>Filter {section}</h2>
        <button aria-label="Close filters" onClick={() => panel.current?.hidePopover()}>×</button>
      </header>
      <label className="filter-search">
        Search {section}
        <input
          type="text"
          aria-label={`Search ${section}`}
          placeholder={`Search ${section}…`}
          value={ui.search}
          onChange={(event) => search(event.currentTarget.value)}
        />
      </label>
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
                  onChange={() => setSort(section as ListSection, option.id)}
                />
                <span>{option.label}</span>
              </label>
            ))}
          </div>
        </fieldset>
      ) : null}
      <div className="filter-panel-options">{children}</div>
      <footer className="filter-panel-footer">
        <button className="button outline" onClick={() => { search(""); if (sorts) setSort(section as ListSection, DEFAULT_SORT); onReset(); }}>Reset filters</button>
        <button className="button primary" onClick={() => panel.current?.hidePopover()}>Show results</button>
      </footer>
    </div>
  );
}
