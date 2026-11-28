import { posts } from "#lib/fixtures";
import { showFixtureMedia, type PostMediaView } from "#lib/demo-post-store";
import type { Post } from "#lib/types";
import { pictureSrc, videoOff } from "#lib/media";

/**
 * Preview fixtures for posts with several attachments, a video with its duration, and AI labels
 * (states a fixture post alone cannot show). The media are the demo post photos and clips.
 */
const photos = posts.filter((post) => post.image && !post.video).map((post) => post.image!);
const clip = posts.find((post) => post.video)!;

const photo = (index: number, portrait = false): PostMediaView => {
  // Media-off mode swaps the photos for generated placeholders like every other fixture.
  const url = pictureSrc(`preview/photo-${index}`, photos[index % photos.length], portrait ? "portrait" : "landscape");
  return { kind: "image", source: url, feed: url, thumbnail: url, width: portrait ? 900 : 1600, height: portrait ? 1350 : 1000 };
};

function fixture(id: string, base: Post, extra: Partial<Post>, media: PostMediaView[]): Post {
  showFixtureMedia(id, media);
  const post: Post = { ...structuredClone(base), id, ...extra };
  delete post.image;
  delete post.video;
  return post;
}

const base = posts.find((post) => post.id.startsWith("demo-post-") && post.image)!;

/** Three photos, the first one labelled AI generated. */
export const aiPhotosPost = () => fixture("preview-ai-photos", base, { aiMedia: [0], ai: true }, [photo(0), photo(1), photo(2, true)]);
/** Three photos, the first and the last labelled AI generated (the viewer labels only those). */
export const aiMixedPost = () => fixture("preview-ai-mixed", base, { aiMedia: [0, 2], ai: true }, [photo(3), photo(4), photo(5)]);
/** A video with its duration, labelled AI generated. */
const poster = pictureSrc("preview/clip", clip.image ?? photos[0]);
export const aiVideoPost = () => fixture("preview-ai-video", clip, { aiMedia: [0], ai: true }, [{
  kind: "video", source: videoOff(clip.video) ? "" : clip.video!, feed: poster, thumbnail: poster, width: 1600, height: 900, duration: 14,
}]);
/** Several photos without labels (the photo-count badge alone). */
export const photosPost = () => fixture("preview-photos", base, { ai: false }, [photo(6), photo(7)]);

/** A long feed: the fixture posts repeated with their own ids (windowing and paging). */
export function longFeed(count: number): Post[] {
  const source = posts.filter((post) => post.authorId !== "me");
  return Array.from({ length: count }, (_, index) => {
    const seed = source[index % source.length];
    return { ...structuredClone(seed), id: `${seed.id}--${index}` };
  });
}
