import AddGlyph from "./AddGlyph";
import { matchesPost } from "#lib/search-text";
import SharedVisitPost from "./SharedVisitPost";
import { sharedVisitFor } from "#lib/shared-visit";
import { useEffect, useId, useRef, useState } from "react";
import { PostsAsPublicContext } from "#lib/post-place";
import { REAL_BACKEND } from "#lib/backend";
import { DEMO_TODAY, flatList, groupByNewest, postDate } from "#lib/list-groups";
import { profileViewsOf } from "#lib/floating";
import { openPanel } from "#lib/panels";
import { openAuthorPosts } from "#lib/author-profile";
import { useStore } from "#lib/store";
import type { PostAudienceFilter } from "#lib/circles";
import type { Post } from "#lib/types";
import PostSheet from "./PostSheet";
import FilterPanel from "./FilterPanel";
import PostCard from "./PostCard";
import PostsOverview from "./PostsOverview";
import AiMediaToggle from "./AiMediaToggle";
import { aiFilter, setHideAiMedia, withoutAiMedia } from "#lib/ai-filter";
import { isBlocked } from "#lib/blocks";
import ViewControls from "./ViewControls";
import SectionFilter, { FILTER_FROM, SectionViews } from "./SectionFilter";
import { hasPostMedia } from "./PostGrid";
import { REFINED } from "#lib/refined";
import PostComposer, { focusPostComposer } from "./PostComposer";
import { clearOwnPostTarget, type ownPostTarget } from "#lib/own-post-route";
import { backend } from "#lib/backend";
import type { ModerationStanding } from "#lib/backend/types";
import { nextStepText } from "#lib/moderation-copy";
import { t } from "#lib/i18n";

interface Props {
  posts: Post[];
  name: string;
  personId: string;
  own?: boolean;
  /** Your own profile seen as everyone sees it: posts without their audience icons. */
  publicView?: boolean;
  dummy?: boolean;
  target?: ReturnType<typeof ownPostTarget>;
}

export default function ProfilePosts({ posts, name, personId, own, publicView, dummy, target }: Props) {
  useStore();
  const id = useId();
  const view = profileViewsOf(personId).posts;
  const { sort, audience } = view;
  // Too few posts for a filter button, and so for its other views: then nothing may be missing from the one shown.
  const few = REFINED && posts.length < FILTER_FROM;
  const grid = !target && view.grid && !(few && !posts.every(hasPostMedia));
  const map = !target && view.map;
  const query = target ? "" : view.query;
  const composer = useRef<HTMLDivElement>(null);
  const [cluster, setCluster] = useState<string[]>([]);
  // A post opened by share link is pinned at the top of its author's tab (lib/shared-visit.ts).
  const visit = sharedVisitFor(personId);
  // A hidden-post notice (email, push or in-app) opens the post pinned at the top, marked, with
  // the next step and Appeal. Only its author sees it (owner decision, 30 Nov 2026).
  const hiddenPost = own && target ? posts.find((post) => post.id === target.id && (post.status === "restricted" || post.status === "removed")) : undefined;
  const [standing, setStanding] = useState<ModerationStanding | null>(null);
  const notice = target?.notice ?? null;
  useEffect(() => {
    if (!hiddenPost) return;
    let live = true;
    void backend().posts.moderation?.().then((value) => {
      if (!live) return;
      setStanding(value ?? null);
      const ids = (value?.notices ?? []).filter((entry) => !entry.seen && (entry.id === notice || entry.post_id === hiddenPost.id)).map(({ id }) => id);
      if (ids.length) void backend().posts.noticesSeen?.(ids).catch(() => {});
    }).catch(() => {});
    requestAnimationFrame(() => document.querySelector(`[data-hidden-post]`)?.scrollIntoView({ block: "start", behavior: "instant" }));
    return () => { live = false; };
  }, [hiddenPost?.id, notice]);
  const listed = (visit ? posts.filter((post) => post.id !== visit.sourceId) : posts)
    .filter((post) => !isBlocked(post.authorId) && post.id !== hiddenPost?.id);
  const matching = target ? listed : listed.filter((post) =>
    (audience === "all" || post.audience === audience) &&
    matchesPost(query, post, name),
  );
  // "Hide AI-generated media" (lib/ai-filter.ts); an own-post link always shows its post.
  const ai = withoutAiMedia(matching, aiFilter.hide && !target);
  const filtered = ai.kept;
  const pinnedPosts = (map || target ? [] : filtered.filter((post) => post.profilePinnedAt))
    .sort((a, b) => Date.parse(b.profilePinnedAt!) - Date.parse(a.profilePinnedAt!));
  const pinnedIds = new Set(pinnedPosts.map(({ id }) => id));
  const chronological = filtered.filter(({ id }) => !pinnedIds.has(id));
  const groups = sort === "newest"
    ? groupByNewest(chronological, (post) => post.createdAt ? new Date(post.createdAt) : postDate(post.time), REAL_BACKEND ? new Date() : DEMO_TODAY)
    : flatList(chronological);
  const open = (postId: string) => openPanel({ kind: "post", id: postId }, { preserveParent: true });

  return (
    <PostsAsPublicContext.Provider value={!!publicView}>
    <div className="profile-view-section">
      {own ? (
        <>
          <div ref={composer} className="posts-composer-slot"><PostComposer onPublished={(hasAttachments) => {
            if (!hasAttachments) view.grid = false;
            if (target) clearOwnPostTarget();
          }} /></div>
          <button type="button" className="add-fab sc-appshell profile-post-compose-fab"
            aria-label={t("posts.a11yCreatePost")} onClick={() => { view.map = false; focusPostComposer(composer.current); }}><AddGlyph /></button>
        </>
      ) : null}
      {REFINED && posts.length > 0 ? <SectionFilter filterId={id} query={query} label={t("posts.a11yProfileViews")} few={few}
        map={{ on: map, set: (on) => { if (on && target) clearOwnPostTarget(); view.map = on; } }} /> : null}
      {posts.length > 0 && <>
      {REFINED ? null : <div className="profile-view-controls" role="group" aria-label={t("posts.a11yProfileViews")}>
        <ViewControls
          filterId={id}
          search={query}
          mapOn={map}
          gridOn={grid}
          onMap={() => { if (target) clearOwnPostTarget(); view.map = !map; }}
          onGrid={() => { if (target) clearOwnPostTarget(); view.grid = !grid; view.map = false; }}
        />
      </div>}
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
        {REFINED ? <SectionViews filterId={id} grid={grid} onGrid={() => { if (target) clearOwnPostTarget(); view.grid = !grid; view.map = false; }}
          onMap={() => { if (target) clearOwnPostTarget(); view.map = true; }} /> : null}
        <label>
          {t("posts.visibilityLabel")}
          <select value={audience} onChange={(event) => { view.audience = event.target.value as PostAudienceFilter; }}>
            <option value="all">{t("posts.visibilityAll")}</option>
            <option value="public">{t("posts.visibilityPublic")}</option>
            <option value="met">{t("posts.visibilityMet")}</option>
            <option value="close">{t("posts.visibilityClose")}</option>
          </select>
        </label>
        <AiMediaToggle />
      </FilterPanel>
      </>}
      <PostsOverview dummy={dummy}
        query={query}
        profile
        scope={`profile:${personId}`}
        top={<>{hiddenPost ? <section className="hidden-post-pin" aria-label={t("posts.a11yHiddenPost")} data-hidden-post={hiddenPost.id}>
          {nextStepText(standing) ? <p className="hidden-post-next" data-next-step>{nextStepText(standing)}</p> : null}
          <PostCard post={hiddenPost} dummy={dummy} onAuthor={(id) => void openAuthorPosts(id)} />
        </section> : visit ? <SharedVisitPost where="profile" /> : null}
          {pinnedPosts.length > 0 && <section className="profile-pinned-posts" aria-label={t("posts.pinnedPosts")}>
            <h2>{t("posts.pinnedPosts")}</h2>
            {pinnedPosts.map((post) => <div data-post-id={post.id} key={post.id}>
              <PostCard post={post} dummy={dummy} onAuthor={(id) => void openAuthorPosts(id)} />
            </div>)}
          </section>}
        </>}
        aiHidden={ai.hidden}
        groups={groups}
        grid={grid}
        target={hiddenPost ? undefined : target}
        map={posts.length > 0 && map}
        onCollapse={() => { view.map = false; }}
        onOpen={open}
        // The name and avatar always open the author's profile (owner, 30 Nov 2026), here too.
        onAuthor={(id) => void openAuthorPosts(id)}
        onPins={(ids) => setCluster(ids)}
        empty={!posts.length ? <p className="empty">{t("posts.noPostsYet")}</p>
          : pinnedPosts.length ? <></> : undefined}
      />
      {cluster.length ? (
        <PostSheet label={t(cluster.length === 1 ? "posts.sheetPost" : "posts.sheetPostsHere")} closeLabel={t(cluster.length === 1 ? "posts.closePost" : "posts.closePosts")}
          onClose={() => setCluster([])}>
          {filtered.filter((post) => cluster.includes(post.id)).map((post) => (
            <PostCard key={post.id} post={post} dummy={dummy} query={query} onAuthor={(id) => { setCluster([]); void openAuthorPosts(id); }} />
          ))}
        </PostSheet>
      ) : null}
    </div>
    </PostsAsPublicContext.Provider>
  );
}
