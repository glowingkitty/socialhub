/** Where a connected account's own page is, built from its public handle; none when that is unclear. */
import type { BufferChannel } from "./crosspost";

const NAME = /^[\p{L}\p{N}._-]+$/u;

export function networkProfileUrl(channel: Pick<BufferChannel, "service" | "handle">): string | undefined {
  const handle = channel.handle?.trim().replace(/^@/, "");
  if (!handle) return undefined;
  if (channel.service === "mastodon") {
    const [user, host, more] = handle.split("@");
    return !more && user && host && NAME.test(user) && /^[a-z0-9-]+(\.[a-z0-9-]+)+$/i.test(host) ? `https://${host}/@${user}` : undefined;
  }
  if (!NAME.test(handle)) return undefined;
  switch (channel.service) {
    case "bluesky": return `https://bsky.app/profile/${handle}`;
    case "instagram": return `https://www.instagram.com/${handle}/`;
    case "threads": return `https://www.threads.net/@${handle}`;
    case "twitter": return `https://x.com/${handle}`;
    case "tiktok": return `https://www.tiktok.com/@${handle}`;
    case "youtube": return `https://www.youtube.com/@${handle}`;
    // Facebook and LinkedIn handles don't say whether they are a person's or a page's.
    default: return undefined;
  }
}
