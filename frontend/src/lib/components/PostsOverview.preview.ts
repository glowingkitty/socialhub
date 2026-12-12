import { posts } from "#lib/fixtures";
import { registerRemoteMedia } from "#lib/demo-post-store";
import { hasPostMedia } from "./PostGrid";
import { aiMixedPost, aiPhotosPost, aiVideoPost, longFeed, photosPost } from "./post-preview-media";
export const layout = "fill";

const onOpen = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const onAuthor = (detail: string) => document.dispatchEvent(new CustomEvent("preview-author", { detail }));

export default {
  groups: [{ key: "Berlin", heading: { title: "Berlin", kicker: "Posts from close friends nearby" }, items: posts.slice(0, 10) }],
  grid: true,
  map: false,
  onCollapse: () => {},
  onOpen,
  onAuthor,
};

// The main feed pages its posts: 10, the "Around you" break, then "Show more posts".
const feed = longFeed(25);
const pagedGroups = [
  { key: "Berlin", heading: { title: "Berlin", kicker: "Posts from close friends nearby" }, items: feed.slice(0, 6) },
  { key: "Potsdam", heading: { title: "Potsdam", kicker: "Posts from people you've met nearby" }, items: feed.slice(6) },
];
const media = longFeed(80).filter(hasPostMedia).slice(0, 25);
const pagedGridGroups = [
  { key: "Berlin", heading: { title: "Berlin", kicker: "Posts from close friends nearby" }, items: media.slice(0, 4) },
  { key: "Potsdam", heading: { title: "Potsdam", kicker: "Posts from people you've met nearby" }, items: media.slice(4) },
];
const long = longFeed(150);
const ai = [aiPhotosPost(), aiVideoPost(), aiMixedPost(), photosPost()];

// A live post whose photo the server no longer has (Marco, 12 Dec 2026): "Photo or video not
// available" with Try again, never a silent placeholder. Native: `-SHPostsPreview mediaUnavailable`.
function unavailablePost() {
  const base = posts.find((post) => post.authorId !== "me" && post.image) ?? posts[0];
  const post = { ...base, id: "media-unavailable", image: undefined, imageAlt: undefined };
  // The first load finds nothing (410); Try again loads a generated photo (proof of recovery).
  let tries = 0;
  registerRemoteMedia(post.id, [{ index: 0, mime: "image/png", size: 1, preview: true }], async () => {
    if (tries++ === 0) throw new Error("410: expired");
    const canvas = new OffscreenCanvas(800, 600);
    const g = canvas.getContext("2d")!;
    const fill = g.createLinearGradient(0, 0, 800, 600);
    fill.addColorStop(0, "#2f6f8f");
    fill.addColorStop(1, "#e0a23a");
    g.fillStyle = fill;
    g.fillRect(0, 0, 800, 600);
    return (await canvas.convertToBlob({ type: "image/png" })).arrayBuffer();
  });
  return post;
}

export const variants = {
  list: { grid: false },
  // "Hide AI-generated media" on: the count line, and the latest own post (with AI media)
  // collapsed instead of hidden.
  aiFilterPinned: { grid: false, pinned: { ...aiPhotosPost(), authorId: "me" }, pinnedCollapsed: true, aiHidden: 3 },
  /** "Your latest post" (owner, 5 Dec 2026): a compact row in the list, one row of own media in the grid. */
  latestPhoto: { grid: false, pinned: { ...photosPost(), authorId: "me", location: { label: "xHain", latitude: 52.51, longitude: 13.45, precision: "exact" as const } } },
  latestText: { grid: false, pinned: posts.find((post) => post.authorId === "me" && !hasPostMedia(post)) },
  latestGrid: { grid: true, ownMedia: [{ ...photosPost(), authorId: "me" }, { ...aiVideoPost(), authorId: "me", ai: false, aiMedia: [] }, { ...aiMixedPost(), id: "preview-own-3", authorId: "me" }] },
  empty: { groups: [] },
  paged: { grid: false, groups: pagedGroups, paging: {} },
  pagedGrid: { grid: true, groups: pagedGridGroups, paging: {} },
  long: { grid: false, groups: [{ key: "Berlin", heading: { title: "Berlin", kicker: "Posts nearby" }, items: long }], paging: {} },
  longGrid: { grid: true, groups: [{ key: "Berlin", heading: { title: "Berlin", kicker: "Posts nearby" }, items: long.filter(hasPostMedia) }], paging: {} },
  /** Every post at once (profiles do not page): windowing alone. */
  longUnpaged: { grid: false, groups: [{ key: "all", heading: null, items: long }] },
  ai: { grid: false, groups: [{ key: "ai", heading: null, items: ai }] },
  aiGrid: { grid: true, groups: [{ key: "ai", heading: null, items: ai }] },
  get mediaUnavailable() {
    return { grid: false, groups: [{ key: "unavailable", heading: null, items: [unavailablePost(), ...posts.slice(1, 3)] }] };
  },
};
