import { matchesPost } from "#lib/search-text";
import { useId, useState } from "react";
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
import ViewControls from "./ViewControls";

interface Props {
  posts: Post[];
  name: string;
  personId: string;
}

export default function ProfilePosts({ posts, name, personId }: Props) {
  useStore();
  const id = useId();
  const view = profileViewsOf(personId).posts;
  const { grid, map, query, sort, audience } = view;
  const [cluster, setCluster] = useState<string[]>([]);
  const filtered = posts.filter((post) =>
    (audience === "all" || post.audience === audience) &&
    matchesPost(query, post, name),
  );
  const groups = sort === "newest"
    ? groupByNewest(filtered, (post) => post.createdAt ? new Date(post.createdAt) : postDate(post.time), REAL_BACKEND ? new Date() : DEMO_TODAY)
    : flatList(filtered);
  const open = (postId: string) => openPanel({ kind: "post", id: postId }, { preserveParent: true });

  return (
    <div className="profile-view-section">
      {posts.length > 0 && <>
      <div className="profile-view-controls" role="group" aria-label="Profile post views">
        <ViewControls
          filterId={id}
          search={query}
          mapOn={map}
          gridOn={grid}
          onMap={() => { view.map = !map; }}
          onGrid={() => { view.grid = !grid; view.map = false; }}
        />
      </div>
      <FilterPanel
        section="posts"
        count={filtered.length}
        local={{ id, query, sort, onSearch: (value) => { view.query = value; }, onSort: (value) => { view.sort = value; } }}
        active={audience !== "all"}
        onReset={() => { view.audience = "all"; }}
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
      </FilterPanel>
      </>}
      <PostsOverview
        query={query}
        profile
        groups={groups}
        grid={grid}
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
              <PostCard key={post.id} post={post} query={query} onAuthor={() => setCluster([])} />
            ))}
          </div>
        </Modal>
      ) : null}
    </div>
  );
}
