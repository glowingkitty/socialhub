import {posts} from '#lib/fixtures';
import { demoVideo } from '#lib/media';
const action=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'media-viewer'}));
export default {post:structuredClone(posts[0]),onClose:action,onAuthor:action};
export const variants={video:{post:{...structuredClone(posts[1]),video:demoVideo('studio-moment'),mediaLayout:'portrait'},onClose:action,onAuthor:action},portrait:{post:{...structuredClone(posts[1]),mediaLayout:'portrait'},onClose:action,onAuthor:action}};
export const layout='fill';
