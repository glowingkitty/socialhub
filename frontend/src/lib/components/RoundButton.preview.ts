const onClick = () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "round-button" }));

export default { icon: "x", label: "Close", onClick };
export const variants = {
  soft: { icon: "phone", label: "Call", tone: "soft", size: 60, iconSize: 28, filled: true },
  primary: { icon: "plus", label: "Add contact", tone: "primary", size: 56, floating: true },
  surface: { icon: "x", label: "Close", tone: "surface" },
  topBar: { icon: "ellipsis", label: "Open menu", tone: "raised", size: 48, iconSize: 26, stroke: 3 },
  disabled: { disabled: true },
};
