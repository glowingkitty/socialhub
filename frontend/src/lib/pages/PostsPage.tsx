import { sectionHasItems } from "#lib/section-items";
import { REAL_BACKEND } from "#lib/backend/mode";
import { backend } from "#lib/backend";
import PostComposer, { focusPostComposer } from "#lib/components/PostComposer";
import { ownPostHref, fixtureCommentPost } from "#lib/own-post-route";
import PostsOverview from "#lib/components/PostsOverview";
import { DEMO_TODAY, groupByNewest, groupByPlace, postDate, type ListGroup } from "#lib/list-groups";
import FilterPanel from "#lib/components/FilterPanel";
import { Fragment, useEffect, useRef } from "react";
import { hasPostMedia } from "#lib/components/PostGrid";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useMutableState } from "./page-state";
import "./PostsPage.css";
import { openPanel } from "#lib/panels";
import {
  postCircles,
  circleContext,
  type CircleFilter,
  type PostAudienceFilter,
} from "#lib/circles";
import { goto } from "#lib/router";
import { usePage } from "#lib/router";
import { demo, ui, notify } from "#lib/demo";
import PostCard from "#lib/components/PostCard";
import type { Post } from "#lib/types";
import { floating, setMapView, sortOf } from "#lib/floating";
import { personById } from "#lib/demo";

export default function PostsPage() {
  useStore();
  const page = usePage();
  const composer = useRef<HTMLDivElement>(null);
  const focusComposer = () => {
    if (floating.maps.posts) setMapView("posts", false);
    focusPostComposer(composer.current);
  };
  const state = useMutableState(() => ({
    filter: "all" as CircleFilter,
    visibility: "all" as PostAudienceFilter,
    loadingOlder: false,
    openPosts: [] as string[],
  }));
  const now = REAL_BACKEND ? new Date() : DEMO_TODAY;
  const dateOfPost = (post: Post) => post.createdAt ? new Date(post.createdAt) : postDate(post.time, now);
  const latest = demo.posts.filter((post) => post.authorId === demo.me.id).sort((a, b) =>
    (dateOfPost(b)?.getTime() ?? -Infinity) - (dateOfPost(a)?.getTime() ?? -Infinity),
  )[0];
  const groups = postCircles(
    demo.posts.filter((post) => post.authorId !== demo.me.id || post.id === latest?.id),
    demo.people,
    demo.me,
    circleContext(demo.me),
    state.filter,
    state.visibility,
    ui.search,
  );

  // The list: nearby first (grouped by the author's city), newest (by day) or flat.
  const sort = sortOf("posts");
  const entries = groups.flatMap((group) => group.posts
    .filter((post) => post.authorId !== demo.me.id).map((post) => ({ post, group })));
  const pinned = latest && groups.some((group) => group.posts.some((post) => post.id === latest.id)) ? latest : undefined;
  const countable = pinned ? [pinned, ...entries.map(({ post }) => post)] : entries.map(({ post }) => post);
  const listGroups: ListGroup<(typeof entries)[number]>[] =
    sort === "newest"
      ? groupByNewest(entries, ({ post }) => dateOfPost(post), now)
      : groupByPlace("posts", entries, ({ group }) => (group.city ? { city: group.city } : null), circleContext(demo.me).city, ({ group }) => group.title, ({ post }) =>
          personById(post.authorId)?.closeFriend ? "close" : "met",
        );

  const openPosts = state.openPosts.map((id) => demo.posts.find((post) => post.id === id)).filter((post) => !!post);

  const filters: [CircleFilter, string][] = [
    ["all", "Nearby"],
    ["close", "Close friends"],
    ["met", "We’ve met"],
    ["following", "Following"],
    ["discover", "Discover"],
  ];

  useEffect(() => {
    if (page.url.searchParams.get("compose")) {
      focusComposer();
      const url = new URL(page.url.href);
      url.searchParams.delete("compose");
      void goto(url.pathname + url.search + url.hash, {
        replace: true,
        reset: false,
        shallow: true,
      });
    }
  }, [page.url.href]);

  useEffect(() => {
    void backend().posts.refresh?.().catch((error: Error) => notify(error.message));
  }, []);

  const controls = () => (
    <>
      <div
        className={["sc-postspage", "post-controls"].filter(Boolean).join(" ")}
      >
        <div
          role={"tablist"}
          aria-label={"Post filters"}
          className={["sc-postspage", "tabs"].filter(Boolean).join(" ")}
        >
          {filters.map(([value, label], __index) => (
            <Fragment key={__index}>
              <button
                role={"tab"}
                aria-selected={state.filter === value}
                onClick={() => (state.filter = value)}
                className={["sc-postspage"].filter(Boolean).join(" ")}
              >
                {label}
              </button>
            </Fragment>
          ))}
        </div>
        <label
          className={["sc-postspage", "visibility"].filter(Boolean).join(" ")}
        >
          <span
            className={["sc-postspage", "sr-only"].filter(Boolean).join(" ")}
          >
            {"Post visibility"}
          </span>
          <select
            aria-label={"Post visibility"}
            value={state.visibility}
            onChange={(event) => {
              state.visibility = event.currentTarget
                .value as PostAudienceFilter;
            }}
            className={["sc-postspage"].filter(Boolean).join(" ")}
          >
            <option
              value={"all"}
              className={["sc-postspage"].filter(Boolean).join(" ")}
            >
              {"All visible posts"}
            </option>
            <option
              value={"public"}
              className={["sc-postspage"].filter(Boolean).join(" ")}
            >
              {"Public posts"}
            </option>
            <option
              value={"met"}
              className={["sc-postspage"].filter(Boolean).join(" ")}
            >
              {"Posts shared with people met"}
            </option>
            <option value="close">Posts shared with close friends</option>
          </select>
        </label>
        <button
          onClick={(event) => {
            event.currentTarget.closest<HTMLElement>("[popover]")?.hidePopover();
            focusComposer();
          }}
          className={["sc-postspage", "button outline compose"]
            .filter(Boolean)
            .join(" ")}
        >
          {"+ Write a post"}
        </button>
      </div>
    </>
  );
  return (
    <>
      <FilterPanel section="posts" count={floating.maps.posts ? countable.filter((post) => post.location).length : floating.postsGrid ? entries.filter(({ post }) => hasPostMedia(post)).length + Number(!!pinned) : countable.length} active={state.filter !== "all" || state.visibility !== "all"} onReset={() => { state.filter = "all"; state.visibility = "all"; }}>{controls()}</FilterPanel>
      {openPosts.length ? (
        <Modal
          aria-label={openPosts.length === 1 ? "Post" : `${openPosts.length} posts from ${openPosts[0]!.location?.label ?? "here"}`}
          onClose={() => (state.openPosts = [])}
          className="sc-postspage modal post-dialog"
        >
          <button aria-label="Close post" onClick={() => (state.openPosts = [])} className="sc-postspage close">
            ×
          </button>
          <div className="sc-postspage stack post-feed">
            {openPosts.map((post) => (
              <PostCard key={post!.id} post={post!} onAuthor={(id) => { state.openPosts = []; openPanel({ kind: "profile", id }); }} />
            ))}
          </div>
        </Modal>
      ) : null}
      <h1 className="sc-postspage sr-only">Posts</h1>
      <div ref={composer} className="posts-composer-slot">
        <PostComposer />
      </div>
      <PostsOverview query={ui.search}
        pinned={pinned}
        notice={!REAL_BACKEND ? <a className="post-comment-notice" href={ownPostHref(fixtureCommentPost, true)}>Lena commented on your post</a> : undefined}
        groups={listGroups.map((group) => ({ ...group, items: group.items.map(({ post }) => post) }))}
        map={sectionHasItems("posts") && !!floating.maps.posts}
        grid={floating.postsGrid}
        onCollapse={() => setMapView("posts", false)}
        onOpen={(id) => openPanel({ kind: "post", id })}
        onAuthor={(id) => openPanel({ kind: "profile", id })}
        onPins={(ids) => (state.openPosts = ids)}
        footer={backend().posts.hasOlder?.() ? (
          <button className="button outline" disabled={state.loadingOlder} onClick={() => {
            state.loadingOlder = true;
            void backend().posts.loadOlder?.()
              .catch((error: Error) => notify(error.message))
              .finally(() => { state.loadingOlder = false; });
          }}>Load older posts</button>
        ) : null}
      />

    </>
  );
}
