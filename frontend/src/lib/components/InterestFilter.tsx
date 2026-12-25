import { t, useLanguage } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import { interestIcon } from "#lib/interest-icons";
import ChoicePills from "./ChoicePills";
import { FilterOptions, FilterRow } from "./FilterParts";
import { fittingInterests } from "#lib/interest-fit";
import { interestLabel, isShared, matchKey } from "#lib/interests";

interface Props {
  /** The interests the list's items show (lib/interests.ts `interestOptions`). */
  options: string[];
  selected: string[];
  onChange: (selected: string[]) => void;
  /** Your own interests: options you share are marked. */
  mine: Set<string>;
  onEdit?: () => void;
  /** Refined design: opens all interests as a page of the sheet (`InterestOptions`). */
  onOpen?: () => void;
  /** Refined design: events and spaces have tags, people have interests. */
  tags?: boolean;
}

/**
 * The Interests group inside an existing filter menu (People, Events, Spaces). Matches any
 * selected interest; everything is compared on this device.
 */
export default function InterestFilter({ options, selected, onChange, mine, onEdit, onOpen, tags = false }: Props) {
  useLanguage();
  if (!options.length) return null;
  const on = new Set(selected.map(matchKey));
  const choices = (keys: string[]) => keys.map((key) => ({ id: key, label: interestLabel(key), icon: interestIcon(key), hint: isShared(key, mine) ? t("interests.a11yAlsoYoursSuffix") : undefined }));
  if (REFINED) {
    const chosen = options.filter((key) => on.has(matchKey(key))).sort((a, b) => selected.findIndex((key) => matchKey(key) === matchKey(a)) - selected.findIndex((key) => matchKey(key) === matchKey(b)));
    const title = t(tags ? "interests.tags" : "interests.title");
    return <FilterRow icon={tags ? "tag" : "sparkles"} title={title} value={chosen.length ? String(chosen.length) : t("people.filterAny")} onOpen={onOpen}>
      <ChoicePills label={title} selected={chosen} onChange={onChange} choices={choices(fittingInterests(options, chosen))} />
    </FilterRow>;
  }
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
      {onEdit ? <button className="button outline" type="button" onClick={onEdit}>{t("people.setupEdit")}</button> : null}
      <p className="filter-hint">{t("interests.filterHint")}</p>
    </fieldset>
  );
}

/** All interests with a search field: the page behind "Interests ›" in the refined filter sheet. */
export function InterestOptions({ options, selected, onChange, mine }: Omit<Props, "onEdit" | "onOpen">) {
  useLanguage();
  const on = new Set(selected.map(matchKey));
  return <FilterOptions label={t("interests.title")} search={t("interests.searchLabel")} selected={options.filter((key) => on.has(matchKey(key)))} onChange={onChange}
    options={options.map((key) => ({ id: key, label: interestLabel(key), icon: interestIcon(key), hint: isShared(key, mine) ? t("interests.a11yAlsoYoursSuffix") : undefined }))} />;
}
