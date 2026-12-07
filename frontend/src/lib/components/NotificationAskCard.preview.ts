import type { NotificationAskCardProps } from "./NotificationAskCard";

const props: NotificationAskCardProps = {
  kind: "explain",
  title: "Get notified when Anna replies",
  body: "SocialHub tells you about new messages and calls, even when the app is closed. Previews stay end-to-end encrypted.",
  primaryLabel: "Turn on notifications",
  onPrimary: () => {},
  onDismiss: () => {},
  inline: true,
};
export default props;
export const variants: Record<string, NotificationAskCardProps> = {
  "explain-post": { ...props, title: "Get notified when someone comments", body: "Hear about comments and likes on your posts, even when the app is closed." },
  remind: { ...props, kind: "remind", title: "Get notified when someone comments", body: "Notifications are off for SocialHub.", primaryLabel: "Turn on in Settings" },
  "explain-denied": { ...props, primaryLabel: "Turn on in Settings" },
};
