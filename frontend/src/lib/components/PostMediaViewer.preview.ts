import {posts} from '#lib/fixtures';
const action=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'media-viewer'}));
export default {post:structuredClone(posts[0]),onClose:action,onAuthor:action};
export const variants={video:{post:{...structuredClone(posts[1]),video:'/media/studio-moment.mp4',mediaLayout:'portrait'},onClose:action,onAuthor:action},portrait:{post:{...structuredClone(posts[1]),mediaLayout:'portrait'},onClose:action,onAuthor:action}};
export const layout='fill';
