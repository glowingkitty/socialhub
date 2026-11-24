const action = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

export default {
  filterId: "preview-post-filters",
  mapOn: false,
  gridOn: false,
  onMap: action("map"),
  onGrid: action("grid"),
};

export const variants = {
  grid: { gridOn: true },
  map: { mapOn: true },
  collapsed: { initiallyCollapsed: true },
};
