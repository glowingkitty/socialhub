const action = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

export default {
  filterId: "preview-post-filters",
  mapOn: false,
  gridOn: false,
  onMap: action("map"),
  onGrid: action("grid"),
  onSearch: action("search"),
};

export const variants = {
  grid: { gridOn: true },
  map: { mapOn: true },
  people: { onGrid: undefined },
  collapsed: { initiallyCollapsed: true },
};
