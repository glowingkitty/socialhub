import { bufferState } from "#lib/crosspost";
import { previewConnected } from "./crosspost-preview";

// Invented accounts on example.org, so the menu shows networks without a real connection.
bufferState.view = { ...previewConnected, channels: previewConnected.channels?.filter(({ service }) => service === "mastodon" || service === "bluesky") };
const page = "Preview";
/** The menu with connected networks (`R2Settings`). */
export default {
  className: "sc-appshell menu",
  onClose: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close" })),
  me: { name: "Alex", handle: "@alex", onOpen: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "profile" })) },
  groups: [["account", "Account"], ["plan", "Plan and billing"], ["connected", "Cross-posting"], ["privacy", "Privacy"], ["security", "Security"],
    ["notifications", "Notifications", "On"], ["appearance", "Appearance", "Dark"], ["ai", "AI"], ["storage", "Storage and data"], ["backups", "Backups"],
    ["report-problem", "Report a problem"], ["legal", "Legal"]].map(([id, label, value]) => ({ id, label, value, content: page })),
};
