/** The filters of Posts in the refined design, inside FilterPanel with the parts People uses. */
import { useState } from "react";
import { aiFilter, setHideAiMedia } from "#lib/ai-filter";
import type { CircleFilter, PostAudienceFilter } from "#lib/circles";
import { setSort, sortOf } from "#lib/floating";
import { sortsFor, type ListSort } from "#lib/list-groups";
import { t } from "#lib/i18n";
import ChoicePills from "./ChoicePills";
import FilterPanel from "./FilterPanel";
import { FilterList, FilterListRow, FilterOptions, FilterRow, type FilterOption } from "./FilterParts";
import type { LucideName } from "./Lucide";
import { setPostsLoud, usePostsLoud } from "./PostAudioPlayer";

interface Props {
  relation: CircleFilter;
  visibility: PostAudienceFilter;
  count: number;
  onRelation: (relation: CircleFilter) => void;
  onVisibility: (visibility: PostAudienceFilter) => void;
}

const RELATIONS: { id: CircleFilter; icon: LucideName; label: () => string }[] = [
  { id: "all", icon: "navigation", label: () => t("posts.filterNearby") },
  { id: "close", icon: "heart", label: () => t("posts.filterClose") },
  { id: "met", icon: "users", label: () => t("posts.filterMet") },
  { id: "following", icon: "bell", label: () => t("posts.filterFollowing") },
  { id: "discover", icon: "compass", label: () => t("posts.filterDiscover") },
];

export default function PostsFilterSheet({ relation, visibility, count, onRelation, onVisibility }: Props) {
  const [page, setPage] = useState<"visibility" | "sort" | null>(null);
  const loud = usePostsLoud();
  const sorts = sortsFor("posts");
  const sort = sortOf("posts");
  const visibilities: FilterOption[] = [
    { id: "all", icon: "eye", label: t("posts.visibilityAll") },
    { id: "public", icon: "globe", label: t("posts.visibilityPublic") },
    { id: "met", icon: "users", label: t("posts.visibilityMet") },
    { id: "close", icon: "heart", label: t("posts.visibilityClose") },
  ];
  const pages = {
    visibility: () => ({ title: t("posts.visibilityLabel"), content: <FilterOptions single label={t("posts.visibilityLabel")} options={visibilities} selected={[visibility]} onChange={([value]) => onVisibility(value as PostAudienceFilter)} /> }),
    sort: () => ({ title: t("shell.sort"), content: <FilterOptions single label={t("shell.sort")} options={sorts} selected={[sort]} onChange={([value]) => setSort("posts", value as ListSort)} /> }),
  };
  const media = [aiFilter.hide ? "ai" : "", loud ? "loud" : ""].filter(Boolean);
  const activeCount = [relation !== "all", visibility !== "all", aiFilter.hide].filter(Boolean).length;
  return <FilterPanel section="posts" count={count} activeCount={activeCount} active={activeCount > 0} ownSort
    page={page ? pages[page]() : null} onBack={() => setPage(null)}
    onReset={() => { onRelation("all"); onVisibility("all"); setHideAiMedia(false); }}>
    <FilterRow icon="users" title={t("people.filterShow")}>
      <ChoicePills single label={t("posts.a11yPostFilters")} selected={[relation]} onChange={([value]) => onRelation(value as CircleFilter)}
        choices={RELATIONS.map(({ id, icon, label }) => ({ id, icon, label: label() }))} />
    </FilterRow>
    <FilterList>
      <FilterListRow icon="eye" title={t("posts.visibilityLabel")} value={visibilities.find(({ id }) => id === visibility)?.label} onOpen={() => setPage("visibility")} />
      <FilterListRow icon="arrow-up-down" title={t("shell.sort")} value={sorts.find(({ id }) => id === sort)?.label} onOpen={() => setPage("sort")} />
    </FilterList>
    <FilterOptions label={t("people.filterTitle")} options={[{ id: "ai", icon: "sparkles", label: t("posts.hideAiMedia") }, { id: "loud", icon: "mic", label: t("composer.loudMode") }]}
      selected={media} onChange={(next) => { setHideAiMedia(next.includes("ai")); setPostsLoud(next.includes("loud")); }} />
  </FilterPanel>;
}
