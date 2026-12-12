import type { MenuAction } from "./ActionsMenu";

const actions: MenuAction[] = [
  { id: "edit", label: "Edit post", icon: "edit", run: () => {} },
  { id: "delete", label: "Delete post", icon: "delete", danger: true, run: () => {} },
];
export default {
  label: "Post options",
  actions,
  anchor: { x: 265, y: 80 },
  opener: null,
  onClose: () => {},
};
