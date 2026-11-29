import { matchesPost } from "#lib/search-text";
import { useId, useRef, useState } from "react";
import { REAL_BACKEND } from "#lib/backend";
import { DEMO_TODAY, flatList, groupByNewest, postDate } from "#lib/list-groups";
import { profileViewsOf } from "#lib/floating";
import { openPanel } from "#lib/panels";
import { useStore } from "#lib/store";
import type { PostAudienceFilter } from "#lib/circles";
import type { Post } from "#lib/types";
import Modal from "#lib/Modal";
import FilterPanel from "./FilterPanel";
import PostCard from "./PostCard";
import PostsOverview from "./PostsOverview";
import AiMediaToggle from "./AiMediaToggle";
import { aiFilter, setHideAiMedia, withoutAiMedia } from "#lib/ai-filter";
import ViewControls from "./ViewControls";
import PostComposer, { focusPostComposer } from "./PostComposer";
import { clearOwnPostTarget, type ownPostTarget } from "#lib/own-post-route";

interface Props {
  posts: Post[];
  name: string;
  personId: string;
  own?: boolean;
  dummy?: boolean;
  target?: ReturnType<typeof ownPostTarget>;
}

export default function ProfilePosts({ posts, name, personId, own, dummy, target }: Props) {
  useStore();
  const id = useId();
  const view = profileViewsOf(personId).posts;
  const { sort, audience } = view;
  const grid = !target && view.grid;
  const map = !target && view.map;
  const query = target ? "" : view.query;
  const composer = useRef<HTMLDivElement>(null);
  const [cluster, setCluster] = useState<string[]>([]);
  const matching = target ? posts : posts.filter((post) =>
    (audience === "all" || post.audience === audience) &&
    matchesPost(query, post, name),
  );
  // "Hide AI-generated media" (lib/ai-filter.ts); an own-post link always shows its post.
  const ai = withoutAiMedia(matching, aiFilter.hide && !target);
  const filtered = ai.kept;
  const groups = sort === "newest"
    ? groupByNewest(filtered, (post) => post.createdAt ? new Date(post.createdAt) : postDate(post.time), REAL_BACKEND ? new Date() : DEMO_TODAY)
    : flatList(filtered);
  const open = (postId: string) => openPanel({ kind: "post", id: postId }, { preserveParent: true });

  return (
    <div className="profile-view-section">
      {own ? (
        <>
          <div ref={composer} className="posts-composer-slot"><PostComposer onPublished={(hasAttachments) => {
            if (!hasAttachments) view.grid = false;
            if (target) clearOwnPostTarget();
          }} /></div>
          <button type="button" className="add-fab sc-appshell profile-post-compose-fab"
            aria-label="Create post" onClick={() => { view.map = false; focusPostComposer(composer.current); }}>+</button>
        </>
      ) : null}
      {posts.length > 0 && <>
      <div className="profile-view-controls" role="group" aria-label="Profile post views">
        <ViewControls
          filterId={id}
          search={query}
          mapOn={map}
          gridOn={grid}
          onMap={() => { if (target) clearOwnPostTarget(); view.map = !map; }}
          onGrid={() => { if (target) clearOwnPostTarget(); view.grid = !grid; view.map = false; }}
        />
      </div>
      <FilterPanel
        section="posts"
        count={filtered.length}
        local={{ id, query, sort, onSearch: (value) => {
          if (target) { view.grid = false; clearOwnPostTarget(); }
          view.query = value;
        }, onSort: (value) => { view.sort = value; } }}
        active={audience !== "all" || aiFilter.hide}
        onReset={() => { view.audience = "all"; setHideAiMedia(false); }}
      >
        <label>
          Post visibility
          <select value={audience} onChange={(event) => { view.audience = event.target.value as PostAudienceFilter; }}>
            <option value="all">All visible posts</option>
            <option value="public">Public posts</option>
            <option value="met">Posts shared with people met</option>
            <option value="close">Posts shared with close friends</option>
          </select>
        </label>
        <AiMediaToggle />
      </FilterPanel>
      </>}
      <PostsOverview dummy={dummy}
        query={query}
        profile
        scope={`profile:${personId}`}
        aiHidden={ai.hidden}
        groups={groups}
        grid={grid}
        target={target}
        map={posts.length > 0 && map}
        onCollapse={() => { view.map = false; }}
        onOpen={open}
        onAuthor={() => {}}
        onPins={(ids) => { if (ids.length === 1) void open(ids[0]); else setCluster(ids); }}
        empty={!posts.length ? <p className="empty">No posts to show yet.</p> : undefined}
      />
      {cluster.length ? (
        <Modal aria-label="Posts at this location" onClose={() => setCluster([])} className="modal sc-postspage post-dialog">
          <button type="button" aria-label="Close posts" className="close" onClick={() => setCluster([])}>×</button>
          <div className="sc-postspage stack post-feed">
            {filtered.filter((post) => cluster.includes(post.id)).map((post) => (
              <PostCard key={post.id} post={post} dummy={dummy} query={query} onAuthor={() => setCluster([])} />
            ))}
          </div>
        </Modal>
      ) : null}
    </div>
  );
}
