import { posts } from '#lib/fixtures';
import { demoVideo } from '#lib/media';
import { aiPhotosPost, aiVideoPost } from './post-preview-media';
const onAuthor=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'author'}));
export default {post:structuredClone(posts[0]),onAuthor};
const demoMedia = { demoStill: { post: structuredClone(posts.find(post => post.id === 'demo-post-folded-light')!), onAuthor }, demoClip: { post: structuredClone(posts.find(post => post.id === 'demo-post-ink-in-motion')!), onAuthor } };
export const variants={...demoMedia,video:{post:{...structuredClone(posts[1]),video:demoVideo('studio-moment'),mediaLayout:'portrait'},onAuthor},textOnly:{post:structuredClone(posts.find(post=>!post.image&&!post.video)!),onAuthor},public:{post:structuredClone(posts[1]),onAuthor},portrait:{post:{...structuredClone(posts[1]),mediaLayout:'portrait'},onAuthor},ai:{post:{...structuredClone(posts[0]),ai:true},onAuthor},aiPhotos:{post:aiPhotosPost(),onAuthor},aiVideo:{post:aiVideoPost(),onAuthor},ownBlocked:{post:{...structuredClone(posts.find(post=>!post.image&&!post.video)!),authorId:'me',audience:'public',status:'blocked',moderationReason:'It looks like a threat of violence.'},onAuthor},ownHeld:{post:{...structuredClone(posts.find(post=>!post.image&&!post.video)!),authorId:'me',audience:'public',status:'held'},onAuthor}};
