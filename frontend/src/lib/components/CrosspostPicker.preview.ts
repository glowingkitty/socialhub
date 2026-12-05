import { previewChannels } from "./crosspost-preview";

const base = {
  id: "crosspost-preview", channels: previewChannels, selected: ["ch_mastodon", "ch_bluesky"], mode: "now",
  problems: {}, onToggle: () => {}, onMode: () => {}, onDone: () => {},
};
export default base;
export const variants = {
  problems: {
    ...base, selected: ["ch_mastodon", "ch_bluesky", "ch_instagram"],
    problems: {
      ch_bluesky: [{ level: "block", text: "Bluesky allows 300 characters; this post has 412." }],
      ch_instagram: [{ level: "block", text: "Instagram needs a photo or video." }],
    },
  },
  queue: { ...base, mode: "queue" },
  empty: { ...base, channels: [], selected: [] },
};
