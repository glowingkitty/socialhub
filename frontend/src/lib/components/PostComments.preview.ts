import {posts} from '#lib/fixtures';
export default {post:structuredClone(posts[0])};
export const variants={empty:{post:structuredClone(posts[1])}};
