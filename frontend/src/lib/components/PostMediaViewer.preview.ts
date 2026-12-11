import {posts} from '#lib/fixtures';
import { demoVideo } from '#lib/media';
import { aiMixedPost, aiVideoPost } from './post-preview-media';
const action=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'media-viewer'}));
export default {post:structuredClone(posts[0]),onClose:action,onAuthor:action};
const demoMedia = { demoClip: { post: structuredClone(posts.find(post => post.id === 'demo-post-ink-in-motion')!), onClose: action, onAuthor: action } };
export const variants={
  publicPost: { post: structuredClone(posts[1]) },
  ...demoMedia,
  speech: { post: { ...structuredClone(posts[0]), video: "/dev/proof-post-speech.mp4" } },
  video:{post:{...structuredClone(posts[1]),video:demoVideo('studio-moment'),mediaLayout:'portrait'}},
  portrait:{post:{...structuredClone(posts[1]),mediaLayout:'portrait'}},
  longCaption:{post:{...structuredClone(posts[0]),text:Array(10).fill(posts[0].text).join("\n\n")}},
  /** Three photos, the first and last labelled AI generated. */
  ai:{post:aiMixedPost()},
  aiVideo:{post:aiVideoPost()},
  emptyCaption:{post:{...structuredClone(posts[0]),text:""}},
};
export const layout='fill';
