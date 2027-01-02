/** Home's filters in the one filter menu: the interests picked as pictures, with their finer topics. */
import { homePicks, pickCount, setPicks, TILES, type Topics } from "#lib/home/picks";
import { tileLabel } from "#lib/home/texts";
import { interestIcon } from "#lib/interest-icons";
import { interestLabel } from "#lib/interests";
import { t } from "#lib/i18n";
import type { LucideName } from "#lib/design/generated/lucide";
import type { PictureType } from "#lib/type-pictures";
import ChoicePills from "./ChoicePills";
import FilterPanel from "./FilterPanel";
import { FilterRow } from "./FilterParts";

const ICONS: Record<PictureType, LucideName> = {
  games: "dices", crafts: "scissors", outdoors: "trees", music: "music", food: "utensils", tech: "cpu", learning: "book-open", community: "users",
};
export default function HomeFilterSheet({ results, near = {} }: { results?: number; near?: Topics }) {
  const picks = homePicks.list;
  const picked = picks.map(({ category }) => category);
  const topics: Topics = Object.fromEntries(picks.map((pick) => [pick.category, pick.topics ?? []]));
  return <FilterPanel section="home" count={results} active={picks.length > 0} activeCount={pickCount()} onReset={() => setPicks([])}>
    <FilterRow icon="sparkles" title={t("home.filterInterests")} value={picks.length ? undefined : t("people.filterAny")}>
      <ChoicePills label={t("home.filterInterests")} selected={picked} onChange={(next) => setPicks(next as PictureType[], topics)}
        choices={TILES.map((id) => ({ id, label: tileLabel(id), icon: ICONS[id] }))} />
    </FilterRow>
    {picks.map(({ category }) => {
      const chosen = topics[category] ?? [];
      const ids = [...new Set([...chosen, ...(near[category] ?? [])])];
      const title = t("home.topicsOf", { name: tileLabel(category) });
      return ids.length ? <FilterRow key={category} icon={ICONS[category]} title={title} value={chosen.length ? String(chosen.length) : t("home.topicsAll")}>
        <ChoicePills label={title} selected={chosen} onChange={(next) => setPicks(picked, { ...topics, [category]: next })}
          choices={ids.map((id) => ({ id, label: interestLabel(id), icon: interestIcon(id) }))} />
      </FilterRow> : null;
    })}
  </FilterPanel>;
}
