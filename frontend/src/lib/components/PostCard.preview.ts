import { posts } from '#lib/fixtures';
import { demoVideo } from '#lib/media';
const onAuthor=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'author'}));
export default {post:structuredClone(posts[0]),onAuthor};
export const variants={video:{post:{...structuredClone(posts[1]),video:demoVideo('studio-moment'),mediaLayout:'portrait'},onAuthor},textOnly:{post:structuredClone(posts.find(post=>!post.image&&!post.video)!),onAuthor},public:{post:structuredClone(posts[1]),onAuthor},portrait:{post:{...structuredClone(posts[1]),mediaLayout:'portrait'},onAuthor},ai:{post:{...structuredClone(posts[0]),ai:true},onAuthor}};
