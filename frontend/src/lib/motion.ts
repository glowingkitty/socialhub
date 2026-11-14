export const panelDuration = 260;
export function reducedMotion() {
  return (
    typeof window !== "undefined" &&
    window.matchMedia("(prefers-reduced-motion: reduce)").matches
  );
}
export const sectionOrder = ["people", "posts", "events", "spaces", "chats"];
export function sectionDirection(from: string, to: string) {
  const a = sectionOrder.indexOf(from),
    b = sectionOrder.indexOf(to);
  return a < 0 || b < 0 || a === b ? 0 : b > a ? 1 : -1;
}
