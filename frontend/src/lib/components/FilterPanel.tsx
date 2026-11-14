import { useId, useRef, useState, type ReactNode } from "react";
import { demo, ui, saveDemo } from "#lib/demo";
import { useStore } from "#lib/store";
import type { Section } from "#lib/types";
import Icon from "./Icon";
import "./FilterPanel.css";

interface Props {
  section: Section;
  active?: boolean;
  onReset: () => void;
  children: ReactNode;
}

export default function FilterPanel({ section, active = false, onReset, children }: Props) {
  useStore();
  const id = useId();
  const panel = useRef<HTMLDivElement>(null);
  const [open, setOpen] = useState(false);

  function search(value: string) {
    ui.search = value;
    demo.sectionQueries[section] = value;
    saveDemo();
  }

  return (
    <>
      <button
        className="sc-appshell filter-fab"
        aria-label="Search and filter"
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-controls={id}
        popoverTarget={id}
        data-active={active || !!ui.search.trim() || undefined}
      >
        <Icon name="filter" />
        {active || ui.search.trim() ? <span className="filter-indicator" /> : null}
      </button>
      <div
        id={id}
        ref={panel}
        popover="auto"
        role="dialog"
        aria-label={`Filter ${section}`}
        className="filter-panel"
        onToggle={(event) => {
          const expanded = event.currentTarget.matches(":popover-open");
          setOpen(expanded);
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
        <div className="filter-panel-options">{children}</div>
        <footer className="filter-panel-footer">
          <button className="button outline" onClick={() => { search(""); onReset(); }}>Reset filters</button>
          <button className="button primary" onClick={() => panel.current?.hidePopover()}>Show results</button>
        </footer>
      </div>
    </>
  );
}
