import {posts} from '#lib/fixtures';
export default {post:structuredClone(posts[0])};
const dated=structuredClone(posts[0]);
dated.comments=[{id:'dated',author:'refinedposts-long-name',text:'I bring the cups.',createdAt:new Date().toISOString()}];
export const variants={empty:{post:structuredClone(posts[1])},dated:{post:dated}};
