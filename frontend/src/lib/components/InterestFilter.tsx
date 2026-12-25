import { t, useLanguage } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import { interestIcon } from "#lib/interest-icons";
import ChoicePills from "./ChoicePills";
import { interestLabel, isShared, matchKey } from "#lib/interests";

interface Props {
  /** The interests the list's items show (lib/interests.ts `interestOptions`). */
  options: string[];
  selected: string[];
  onChange: (selected: string[]) => void;
  /** Your own interests: options you share are marked. */
  mine: Set<string>;
  onEdit?: () => void;
}

/**
 * The Interests group inside an existing filter menu (People, Events, Spaces). Matches any
 * selected interest; everything is compared on this device.
 */
export default function InterestFilter({ options, selected, onChange, mine, onEdit }: Props) {
  useLanguage();
  if (!options.length) return null;
  const on = new Set(selected.map(matchKey));
  return (
    <fieldset className="interest-filter" data-component="InterestFilter">
      <legend>{t("interests.title")}</legend>
      {REFINED ? <ChoicePills label={t("interests.title")} selected={options.filter((key) => on.has(matchKey(key)))} onChange={onChange}
        choices={options.map((key) => ({ id: key, label: interestLabel(key), icon: interestIcon(key), hint: isShared(key, mine) ? t("interests.a11yAlsoYoursSuffix") : undefined }))} />
      : <div className="interest-options">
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
      </div>}
      {onEdit ? <button className="button outline" type="button" onClick={onEdit}>{t("people.setupEdit")}</button> : null}
      <p className="filter-hint">{t("interests.filterHint")}</p>
    </fieldset>
  );
}
