const press = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

export default {
  start: { icon: "phone", label: "Call", filled: true, onClick: press("call") },
  main: { icon: "message-circle", label: "Message", filled: true, onClick: press("message") },
  end: { icon: "heart", label: "Close friend. Change how you know each other", filled: true, onClick: press("relation") },
};
export const variants = {
  event: {
    start: { icon: "star", label: "Interested" },
    main: { icon: "calendar-plus", label: "Join event" },
    end: { icon: "share-2", label: "Share", filled: true },
  },
  long: { main: { icon: "message-circle", label: "Nachrichtenanfrage senden" } },
  single: { start: undefined, end: undefined },
};
