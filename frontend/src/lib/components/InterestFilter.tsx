import { t, useLanguage } from "#lib/i18n";
import { interestLabel, isShared, matchKey } from "#lib/interests";

interface Props {
  /** The interests the list's items show (lib/interests.ts `interestOptions`). */
  options: string[];
  selected: string[];
  onChange: (selected: string[]) => void;
  /** Your own interests: options you share are marked. */
  mine: Set<string>;
}

/**
 * The Interests group inside an existing filter menu (People, Events, Spaces). Matches any
 * selected interest; everything is compared on this device.
 */
export default function InterestFilter({ options, selected, onChange, mine }: Props) {
  useLanguage();
  if (!options.length) return null;
  const on = new Set(selected.map(matchKey));
  return (
    <fieldset className="interest-filter" data-component="InterestFilter">
      <legend>{t("interests.title")}</legend>
      <div className="interest-options">
        {options.map((key) => {
          const checked = on.has(matchKey(key));
          return (
            <label key={key} data-interest={key} data-shared={isShared(key, mine) || undefined}>
              <input type="checkbox" checked={checked} onChange={() => onChange(checked
                ? selected.filter((value) => matchKey(value) !== matchKey(key))
                : [...selected, key])} />
              <span>{interestLabel(key)}{isShared(key, mine) ? <span className="sr-only">{t("interests.a11yAlsoYoursSuffix")}</span> : null}</span>
            </label>
          );
        })}
      </div>
      <p className="filter-hint">{t("interests.filterHint")}</p>
    </fieldset>
  );
}
