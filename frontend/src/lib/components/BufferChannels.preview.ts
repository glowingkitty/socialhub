// i18n-ignore-file: preview fixture (account names and Buffer messages are content)
import { previewMultiAccount } from "./crosspost-preview";
import type { BufferChannelsProps } from "./BufferChannels";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const channels = previewMultiAccount.channels!;
const base: BufferChannelsProps = {
  id: "buffer-preview", channels, selected: ["ch_mastodon", "ch_studio", "ch_bluesky"], kinds: [], compact: false,
  problems: { ch_instagram: [{ level: "block", constraint: "needs_media", text: "Instagram needs a photo or video." }] },
  onToggle: (channel, on) => action({ action: "toggle", channel, on }),
};
export default base;
export const variants = {
  compact: { ...base, compact: true },
  sentAs: { ...base, sentAs: "Fresh bread at the market this morning.\n📍 at Robotics Night" },
};
