import { API_URL } from "./mode";
import type { CorePost } from "./types";
import { registerRemoteMedia, type RemoteMediaItem } from "#lib/demo-post-store";
import type { Post } from "#lib/types";

export interface PublicPost {
  id: string;
  author_id?: string;
  username: string;
  signing_public_key?: string;
  photo_version?: number | null;
  text: string;
  created_at: string;
  edited_at?: string | null;
  profile_pinned_at?: string | null;
  poll?: CorePost["poll"];
  location?: CorePost["location"];
  media?: RemoteMediaItem[];
  labels?: CorePost["labels"];
  crosspost_links?: CorePost["crosspost_links"];
}

export function publicPhotoUrl(id?: string, version?: number | null): string {
  return id && version != null ? `${API_URL}/people/${encodeURIComponent(id)}/profile-image?size=small&v=${version}` : "";
}

export function registerPublicPostMedia(post: PublicPost) {
  if (!post.media?.length) return;
  const mediaURL = (index: number, part: string) => `${API_URL}/public/posts/${encodeURIComponent(post.id)}/media/${index}/${part}`;
  registerRemoteMedia(post.id, post.media, async (index, part) => {
    const response = await fetch(mediaURL(index, part));
    if (!response.ok) throw new Error("Public post media couldn’t load.");
    return response.arrayBuffer();
  }, index => mediaURL(index, "full"));
}

export function publicPostView(post: PublicPost, authorId: string): Post {
  const { location } = post;
  const labels = new Set((post.labels ?? []).filter(label => label?.ai).map(label => label.index));
  const aiMedia = (post.media ?? []).flatMap((item, index) => labels.has(item.index) ? [index] : []);
  return {
    id: post.id, authorId, text: post.text, createdAt: post.created_at, time: "",
    editedAt: post.edited_at ?? undefined,
    profilePinnedAt: post.profile_pinned_at ?? undefined,
    poll: post.poll,
    audience: "public", likes: 0, liked: false, comments: [], crosspostLinks: post.crosspost_links,
    ...(location ? { location: { precision: location.precision, label: location.label, latitude: location.lat_e6 / 1e6, longitude: location.lon_e6 / 1e6 } } : {}),
    ...(aiMedia.length ? { ai: true, aiMedia } : {}),
  };
}
