import "./SegmentedSwitch.css";

export interface SegmentedOption<T extends string> {
  id: T;
  label: string;
}

interface Props<T extends string> {
  /** What the choice is about, for assistive technology ("Upcoming or past events"). */
  label: string;
  options: SegmentedOption<T>[];
  value: T;
  onChange: (value: T) => void;
  /** Prefix for each option's test id (`${testId}-${option}`). */
  testId?: string;
}

/**
 * A small pill switch between two or three views of the same list (Upcoming / Past). Native
 * twin: SegmentedSwitch.swift. Arrow keys move between the options like a radio group.
 */
export default function SegmentedSwitch<T extends string>({ label, options, value, onChange, testId }: Props<T>) {
  function move(step: number) {
    const index = options.findIndex((option) => option.id === value);
    const next = options[(index + step + options.length) % options.length];
    onChange(next.id);
    requestAnimationFrame(() => document.querySelector<HTMLButtonElement>(`[data-segment="${testId ?? label}-${next.id}"]`)?.focus());
  }
  return (
    <div className="segmented-switch" role="radiogroup" aria-label={label} data-component="SegmentedSwitch"
      style={{ gridTemplateColumns: `repeat(${options.length}, minmax(0, 1fr))` }}>
      {options.map((option) => (
        <button key={option.id} type="button" role="radio" aria-checked={value === option.id}
          tabIndex={value === option.id ? 0 : -1}
          data-segment={`${testId ?? label}-${option.id}`} data-testid={testId ? `${testId}-${option.id}` : undefined}
          onClick={() => value !== option.id && onChange(option.id)}
          onKeyDown={(event) => {
            if (event.key === "ArrowRight" || event.key === "ArrowDown") { event.preventDefault(); move(1); }
            if (event.key === "ArrowLeft" || event.key === "ArrowUp") { event.preventDefault(); move(-1); }
          }}
          data-component="SegmentedSwitch">{option.label}</button>
      ))}
    </div>
  );
}
