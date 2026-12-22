export default {
  label: "Upcoming or past events",
  options: [{ id: "upcoming", label: "Upcoming" }, { id: "past", label: "Past" }],
  value: "upcoming",
  onChange: (value: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: value })),
  testId: "events-time",
};

export const variants = {
  past: {
    label: "Upcoming or past events",
    options: [{ id: "upcoming", label: "Upcoming" }, { id: "past", label: "Past" }],
    value: "past",
    onChange: (value: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: value })),
    testId: "events-time",
  },
};
