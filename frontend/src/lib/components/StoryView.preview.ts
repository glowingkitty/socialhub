import type { StoryItem } from "#lib/about-story";

const items: StoryItem[] = [
  { id: "prev0001", visibility: "public", kind: "prompt", prompt: "happiest_when", answer: "I’m out on my bike early, before the city wakes up, with a thermos of coffee." },
  { id: "prev0002", visibility: "met", kind: "project", project: "open-sketchbook" },
  { id: "prev0003", visibility: "met", kind: "prompt", prompt: "ask_me_about", answer: "Sourdough starters, repair cafés and the best benches in Kreuzberg." },
];
export default { personId: "me", label: "My story", items };
export const variants = {
  promptOnly: { items: items.slice(0, 1) },
  empty: { items: [] },
};
