import Lucide, { type LucideName } from "./Lucide";
import "./ChoicePills.css";

export interface Choice { id: string; label: string; icon?: LucideName; hint?: string }

interface Props {
  /** What is being chosen, for screen readers. */
  label: string;
  choices: Choice[];
  selected: string[];
  /** One choice at a time (radio buttons) instead of any number (checkboxes). */
  single?: boolean;
  onChange: (selected: string[]) => void;
}

/**
 * The refined design's choices: pills in one row that scrolls sideways and fades at its ends.
 * Real radio buttons or checkboxes underneath, so arrow keys, Space and focus work as expected.
 */
export default function ChoicePills({ label, choices, selected, single = false, onChange }: Props) {
  return <div className="choice-pills" role={single ? "radiogroup" : "group"} aria-label={label} data-component="ChoicePills">
    {choices.map(({ id, label: text, icon, hint }) => {
      const on = selected.includes(id);
      return <label key={id} className={on ? "choice-pill on" : "choice-pill"} data-choice={id}>
        <input type={single ? "radio" : "checkbox"} name={single ? `choice-${label}` : undefined} checked={on} // i18n-ignore: not shown
          onFocus={(event) => event.currentTarget.parentElement?.scrollIntoView({ block: "nearest", inline: "nearest" })}
          onChange={() => onChange(single ? [id] : on ? selected.filter((value) => value !== id) : [...selected, id])} />
        {icon ? <Lucide name={icon} size={18} /> : null}
        <span>{text}{hint ? <span className="sr-only">{hint}</span> : null}</span>
      </label>;
    })}
  </div>;
}
