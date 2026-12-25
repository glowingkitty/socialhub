import { posts } from '#lib/fixtures';
import { demoVideo } from '#lib/media';
import { aiPhotosPost, aiVideoPost } from './post-preview-media';
import { previewResults } from './crosspost-preview';
import { statement } from '#lib/demo-moderation';
const onAuthor=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'author'}));
export default {post:structuredClone(posts[0]),onAuthor};
const demoMedia = { demoStill: { post: structuredClone(posts.find(post => post.id === 'demo-post-folded-light')!), onAuthor }, demoClip: { post: structuredClone(posts.find(post => post.id === 'demo-post-ink-in-motion')!), onAuthor } };
const previousVersions = {
  post: {
    ...structuredClone(posts.find(post => !post.image && !post.video)!),
    text: 'Meet for tea on Saturday at noon.',
    editedAt: '2026-11-30T09:12:00Z',
    revision: 2,
    previousVersions: [
      { revision: 1, createdAt: '2026-11-30T09:04:00Z', text: 'Meet for tea on Saturday around noon.', place: 'Kiez Café' },
      { revision: 0, createdAt: '2026-11-30T08:51:00Z', text: 'Meet for tea on Saturday.' },
    ],
  },
  onAuthor,
};
const externalPost = {
  post: {
    ...structuredClone(posts[1]),
    crosspostLinks: [
      { service: 'instagram', url: 'https://example.test/instagram/post/1' },
      { service: 'mastodon', url: 'https://example.test/mastodon/post/1' },
      { service: 'bluesky', url: 'https://example.test/bluesky/post/1' },
    ],
  },
  onAuthor,
};
const ownCrossposts = {
  post: {
    ...structuredClone(posts.find(post => !post.image && !post.video)!),
    authorId: 'me',
    audience: 'public',
    crossposts: previewResults,
  },
  onAuthor,
};
export const variants={closeFriends:{post:{...structuredClone(posts[0]),audience:'close'},onAuthor},externalPost,ownCrossposts,...demoMedia,previousVersions,sharedHistory:{...previousVersions,sharedLink:true},guestHistory:{...previousVersions,guestPublic:true},video:{post:{...structuredClone(posts[1]),video:demoVideo('studio-moment'),mediaLayout:'portrait'},onAuthor},textOnly:{post:structuredClone(posts.find(post=>!post.image&&!post.video)!),onAuthor},public:{post:structuredClone(posts[1]),onAuthor},portrait:{post:{...structuredClone(posts[1]),mediaLayout:'portrait'},onAuthor},ai:{post:{...structuredClone(posts[0]),ai:true},onAuthor},aiPhotos:{post:aiPhotosPost(),onAuthor},aiVideo:{post:aiVideoPost(),onAuthor},ownBlocked:{post:{...structuredClone(posts.find(post=>!post.image&&!post.video)!),authorId:'me',audience:'public',status:'blocked',moderationReason:'It looks like a threat of violence.'},onAuthor},ownHeld:{post:{...structuredClone(posts.find(post=>!post.image&&!post.video)!),authorId:'me',audience:'public',status:'held'},onAuthor},editedPaid:{post:{...structuredClone(posts[1]),editedAt:'2026-11-30T09:12:00Z',revision:1,paidPartnership:true},onAuthor},ownRemoved:{post:{...structuredClone(posts.find(post=>!post.image&&!post.video)!),authorId:'me',audience:'met',status:'restricted',moderationReason:'It looks like harassment or bullying of a person.',statement:statement('removed','harassment','It looks like harassment or bullying of a person.','own-removed')},onAuthor},ownPaidQuestion:{post:{...structuredClone(posts.find(post=>!post.image&&!post.video)!),authorId:'me',audience:'public',status:'awaiting_paid_answer'},onAuthor}};
