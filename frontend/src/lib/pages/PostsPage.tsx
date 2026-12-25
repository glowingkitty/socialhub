import { PostsLoudMode } from "#lib/components/PostAudioPlayer";
import { sectionHasItems } from "#lib/section-items";
import AudienceIcon from "#lib/components/AudienceIcon";
import { rememberIdentityKey } from "#lib/generated-avatar";
import { publicPhotoUrl, publicPostView, registerPublicPostMedia, type PublicPost } from "#lib/backend/public-posts";
import { REAL_BACKEND } from "#lib/backend/mode";
import { backend } from "#lib/backend";
import PostComposer, { focusPostComposer } from "#lib/components/PostComposer";
import BottomSheet from "#lib/components/BottomSheet";
import PostsOverview from "#lib/components/PostsOverview";
import { DEMO_TODAY, groupByNewest, groupByPlace, postDate, type ListGroup } from "#lib/list-groups";
import { groupByCircles } from "#lib/circle-order";
import { FILLER_MIXED, fillerGroups, fillerPeople, fillerPosts } from "#lib/demo-filler";
import FilterPanel from "#lib/components/FilterPanel";
import { Fragment, useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { hasPostMedia } from "#lib/components/PostGrid";
import { LATEST_OWN_GRID_MAX } from "#lib/components/LatestOwnPost";
import { useStore } from "#lib/store";
import PostSheet from "#lib/components/PostSheet";
import { useMutableState } from "./page-state";
import "./PostsPage.css";
import { openPanel } from "#lib/panels";
import { openAuthorPosts } from "#lib/author-profile";
import {
  visiblePosts,
  circleContext,
  type CircleFilter,
  type PostAudienceFilter,
} from "#lib/circles";
import { goto } from "#lib/router";
import { usePage } from "#lib/router";
import { demo, ui, notify } from "#lib/demo";
import PostCard from "#lib/components/PostCard";
import { me as sampleMe } from "#lib/fixtures";
import { shownAround } from "#lib/shown-around";
import type { Person, Post } from "#lib/types";
import { floating, setMapView, sortOf } from "#lib/floating";
import { personById } from "#lib/demo";
import { aiFilter, hasAiMedia, setHideAiMedia, withoutAiMedia } from "#lib/ai-filter";
import { isBlocked } from "#lib/blocks";
import AiMediaToggle from "#lib/components/AiMediaToggle";
import SharedVisitPost from "#lib/components/SharedVisitPost";
import { OfflineBanner } from "../components/OfflineBanner";
import { connectivity, offlineFeed } from "../offline";
import { t } from "../i18n";
import ConnectAccountsCard from "#lib/components/ConnectAccountsCard";
import { connectCard, dismissConnectCard, loadConnectCard, showConnectCard } from "#lib/connect-accounts-card";
import { bufferState, crosspostApi } from "#lib/crosspost";
import { useGuestAccount } from "#lib/backend/guest";
import type { PlainKey } from "../moderation-copy";
import { REFINED } from "#lib/refined";
import PostsFilterSheet from "#lib/components/PostsFilterSheet";
import ComposerOverlay from "#lib/components/ComposerOverlay";

export default function PostsPage({ guestPreview, connectCardPreview }: {
  guestPreview?: { posts: PublicPost[]; unavailable: boolean };
  /** Show the connect card whatever the account (previews and screenshots). */
  connectCardPreview?: boolean;
} = {}) {
  useStore();
  const page = usePage();
  const composer = useRef<HTMLDivElement>(null);
  const sheetComposer = useRef<HTMLDivElement>(null);
  const [composerHost] = useState(() => document.createElement("div"));
  const [composerInSheet, setComposerInSheet] = useState(false);
  const [composerClosing, setComposerClosing] = useState(false);
  const signedOut = !!guestPreview;
  const guestAccount = useGuestAccount();
  // The account that can connect Buffer (not a guest, not the demo).
  const bufferAccount = REAL_BACKEND && !signedOut && !guestAccount && crosspostApi() ? demo.me.id : null;
  useEffect(() => { if (bufferAccount) void loadConnectCard(bufferAccount); }, [bufferAccount]);
  const [previewClosed, setPreviewClosed] = useState(false);
  const showConnect = connectCardPreview ? !previewClosed : showConnectCard({
    account: !!bufferAccount, view: bufferState.view,
    dismissed: connectCard.account === bufferAccount ? connectCard.dismissed : null,
  });
  useLayoutEffect(() => {
    // Keep the portal destination stable so moving the form preserves local state and uploads.
    const slot = composerInSheet ? sheetComposer.current : composer.current;
    slot?.append(composerHost);
    // Refined: the plus further down brings the box in ready to write.
    if (REFINED && composerInSheet) focusField();
    return () => composerHost.remove();
  }, [composerHost, composerInSheet, signedOut]);
  /** Focus without moving the page: it stays exactly where the reader was. */
  function focusField() {
    composerHost.querySelector<HTMLTextAreaElement>("[data-post-composer] textarea")?.focus({ preventScroll: true });
  }
  /**
   * Refined (boards "Plus button motion"): at the top of the page the box opens in place; further
   * down it comes in from the top over the page, and closing it leaves the reader where they were.
   */
  function openComposer() {
    if (window.scrollY < 90) { focusField(); return; }
    // The empty slot keeps its height, so nothing below moves.
    if (composer.current) composer.current.style.minHeight = `${composer.current.offsetHeight}px`;
    setComposerInSheet(true);
  }
  function closeComposer() {
    setComposerInSheet(false);
    setComposerClosing(false);
    if (composer.current) composer.current.style.minHeight = "";
  }
  const guestPosts = guestPreview?.posts;
  useEffect(() => { guestPosts?.forEach(registerPublicPostMedia); }, [guestPosts]);
  useEffect(() => {
    if (!REAL_BACKEND) return;
    void backend().events?.refresh().catch(() => undefined);
    void backend().spaces?.refresh().catch(() => undefined);
  }, [signedOut]);
  const focusComposer = () => {
    if (floating.maps.posts) setMapView("posts", false);
    if (REFINED) openComposer();
    else focusPostComposer(composer.current);
  };
  const state = useMutableState(() => ({
    filter: "all" as CircleFilter,
    visibility: "all" as PostAudienceFilter,
    openPosts: [] as string[],
  }));
  const now = REAL_BACKEND ? new Date() : DEMO_TODAY;
  const publicAuthors = new Map<string, Person>();
  const publicPosts = (guestPosts ?? []).filter(({ username, text, location }) =>
    (state.filter === "all" || state.filter === "discover") && (state.visibility === "all" || state.visibility === "public") &&
    `${username} ${text} ${location?.label ?? ""}`.toLocaleLowerCase().includes(ui.search.trim().toLocaleLowerCase()))
    .map((entry) => {
      const id = entry.author_id ?? entry.username;
      rememberIdentityKey(id, entry.signing_public_key);
      publicAuthors.set(id, { ...sampleMe, id, name: entry.username, handle: entry.username,
        avatar: publicPhotoUrl(entry.author_id, entry.photo_version), closeFriend: false });
      return publicPostView(entry, id);
    });
  // Real posts (none in the guest preview), then the demo filler's public posts (demo-filler.ts).
  // People you blocked are left out (lib/blocks.ts).
  const source = guestPreview ? [] : demo.posts.filter((post) => !isBlocked(post.authorId));
  // The filler follows the real feed only once it is complete (no older real posts left to load).
  const filler = guestPreview || (FILLER_MIXED && !backend().posts.hasOlder?.()) ? fillerPosts : [];
  const me = guestPreview ? sampleMe : demo.me;
  const around = guestPreview ? { city: circleContext(me).city, point: undefined } : shownAround();
  const dateOfPost = (post: Post) => post.createdAt ? new Date(post.createdAt) : postDate(post.time, now);
  const ownPosts = source.filter((post) => !guestPreview && post.authorId === me.id).sort((a, b) =>
    (dateOfPost(b)?.getTime() ?? -Infinity) - (dateOfPost(a)?.getTime() ?? -Infinity),
  );
  const latest = ownPosts[0];
  const authors = demo.people;
  const authorOf = (post: Post) => (post.dummy ? fillerPeople : authors).find((person) => person.id === post.authorId) ?? personById(post.authorId);
  const shown = visiblePosts(
    source.filter((post) => post.authorId !== me.id || post.id === latest?.id),
    authors,
    me,
    state.filter,
    state.visibility,
    ui.search,
  );
  // Filler authors are never connections: their posts show under Nearby and Discover only.
  const shownFiller = state.filter === "all" || state.filter === "discover"
    ? visiblePosts(filler.filter((post) => post.authorId !== sampleMe.id), fillerPeople, me, state.filter, state.visibility, ui.search)
    : [];

  // The list: nearby first (widening circles a–e by author), newest (by day) or flat.
  const sort = sortOf("posts");
  // "Hide AI-generated media": only posts that carry the AI label (lib/ai-filter.ts).
  const realAi = withoutAiMedia(guestPreview ? publicPosts : shown.filter((post) => post.authorId !== me.id), aiFilter.hide);
  const fillerAi = withoutAiMedia(shownFiller, aiFilter.hide);
  const realEntries = realAi.kept;
  const keptFiller = fillerAi.kept;
  const aiHidden = realAi.hidden + fillerAi.hidden;
  const entries = [...realEntries, ...keptFiller];
  const pinned = latest && shown.some((post) => post.id === latest.id) ? latest : undefined;
  // Grid: one row of the latest own photo and video posts (text-only posts skipped).
  const ownMedia = withoutAiMedia(
    visiblePosts(ownPosts, authors, me, state.filter, state.visibility, ui.search).filter(hasPostMedia),
    aiFilter.hide,
  ).kept.slice(0, LATEST_OWN_GRID_MAX);
  const countable = pinned ? [pinned, ...entries] : entries;
  const listGroups: ListGroup<Post>[] =
    sort === "newest"
      ? [...groupByNewest(realEntries, (post) => dateOfPost(post), now),
        ...fillerGroups(groupByNewest(keptFiller, (post) => post.createdAt ? new Date(post.createdAt) : postDate(post.time, DEMO_TODAY), DEMO_TODAY))]
      : [...(guestPreview
        ? groupByPlace("posts", realEntries, (post) => post.location ? { city: post.location.label, point: post.location } : null, around.city, undefined, undefined, around.point)
        : groupByCircles("posts", realEntries, authorOf, around.city, around.point)),
        ...fillerGroups(groupByCircles("posts", keptFiller, authorOf, around.city, around.point))];

  const openPosts = state.openPosts.map((id) => [...source, ...publicPosts, ...filler].find((post) => post.id === id)).filter((post) => !!post);

  const filters: [CircleFilter, PlainKey][] = [
    ["all", "posts.filterNearby"],
    ["close", "posts.filterClose"],
    ["met", "posts.filterMet"],
    ["following", "posts.filterFollowing"],
    ["discover", "posts.filterDiscover"],
  ];

  useEffect(() => {
    if (page.url.searchParams.get("compose")) {
      if (!signedOut) { if (REFINED) openComposer(); else setComposerInSheet(true); }
      const url = new URL(page.url.href);
      url.searchParams.delete("compose");
      void goto(url.pathname + url.search + url.hash, {
        replace: true,
        reset: false,
        shallow: true,
      });
    }
  }, [page.url.href, signedOut]);

  useEffect(() => {
    if (!guestPreview) void backend().posts.refresh?.().catch((error: Error) => notify(error.message));
  }, [!!guestPreview]);

  const controls = () => (
    <>
      <div
        className={["sc-postspage", "post-controls"].filter(Boolean).join(" ")}
      >
        <div
          role={"tablist"}
          aria-label={t("posts.a11yPostFilters")}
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
                {value === "close" || value === "met" ? <AudienceIcon kind={value} size={14} /> : null}{t(label)}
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
            {t("posts.visibilityLabel")}
          </span>
          <select
            aria-label={t("posts.visibilityLabel")}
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
              {t("posts.visibilityAll")}
            </option>
            <option
              value={"public"}
              className={["sc-postspage"].filter(Boolean).join(" ")}
            >
              {t("posts.visibilityPublic")}
            </option>
            <option
              value={"met"}
              className={["sc-postspage"].filter(Boolean).join(" ")}
            >
              {t("posts.visibilityMet")}
            </option>
            <option value="close">{t("posts.visibilityClose")}</option>
          </select>
        </label>
        <AiMediaToggle />
        <PostsLoudMode />
        {!guestPreview ? <button
          onClick={(event) => {
            event.currentTarget.closest<HTMLElement>("[popover]")?.hidePopover();
            focusComposer();
          }}
          className={["sc-postspage", "button outline compose"]
            .filter(Boolean)
            .join(" ")}
        >
          {t("posts.writePost")}
        </button> : null}
      </div>
    </>
  );
  const filterCount = floating.maps.posts ? countable.filter((post) => post.location).length : floating.postsGrid ? entries.filter((post) => hasPostMedia(post)).length + ownMedia.length : countable.length;
  return (
    <>
      {connectivity.offline && <OfflineBanner text={offlineFeed()} />}
      {REFINED ? <PostsFilterSheet relation={state.filter} visibility={state.visibility} count={filterCount}
        onRelation={(value) => { state.filter = value; }} onVisibility={(value) => { state.visibility = value; }} />
        : <FilterPanel section="posts" count={filterCount} active={state.filter !== "all" || state.visibility !== "all" || aiFilter.hide} onReset={() => { state.filter = "all"; state.visibility = "all"; setHideAiMedia(false); }}>{controls()}</FilterPanel>}
      {openPosts.length ? (
        <PostSheet
          label={openPosts.length === 1 ? t("posts.sheetPost") : t("posts.sheetPostsFrom", { count: openPosts.length, place: openPosts[0]!.location?.label ?? t("posts.here") })}
          onClose={() => (state.openPosts = [])}
        >
          {openPosts.map((post) => (
            <PostCard key={post!.id} post={post!} author={publicAuthors.get(post!.authorId)} guestPublic={publicAuthors.has(post!.authorId)} onAuthor={(id) => { state.openPosts = []; void openAuthorPosts(id); }} />
          ))}
        </PostSheet>
      ) : null}
      <h1 className="sc-postspage sr-only">{t("posts.heading")}</h1>
      {showConnect && <ConnectAccountsCard
        onConnect={() => { connectCard.settingsRequest += 1; }}
        onDismiss={() => { if (connectCardPreview) setPreviewClosed(true); else void dismissConnectCard(); }} />}
      {!signedOut && <>
        <div ref={composer} className="posts-composer-slot" hidden={composerInSheet && !REFINED} />
        {REFINED && composerInSheet && <ComposerOverlay ref={sheetComposer} closing={composerClosing}
          onClose={() => setComposerClosing(true)} onClosed={closeComposer} />}
        {!REFINED && composerInSheet && <BottomSheet aria-label={t("a11y.createPost")} className="post-create-sheet"
          onClose={() => setComposerInSheet(false)}>
          <div className="post-create-heading">
            <h2>{t("a11y.createPost")}</h2>
            <button type="button" className="close" aria-label={t("a11y.closeNewItem")}
              onClick={() => setComposerInSheet(false)}>×</button>
          </div>
          <div ref={sheetComposer} />
        </BottomSheet>}
        {/* Scheduled as well: the sheets close with a notice of when it goes out (owner, build 14). */}
        {createPortal(<PostComposer keepOpen={REFINED && composerInSheet} onClose={() => { if (REFINED && composerInSheet) setComposerClosing(true); }} onPublished={() => {
          if (REFINED && composerInSheet) setComposerClosing(true); else closeComposer();
        }} />, composerHost)}
      </>}
      <PostsOverview query={ui.search} publicAuthors={publicAuthors}
        top={<SharedVisitPost where="feed" />}
        pinned={pinned}
        ownMedia={ownMedia}
        pinnedCollapsed={!!pinned && aiFilter.hide && hasAiMedia(pinned)}
        aiHidden={aiHidden}
        notice={guestPreview?.unavailable ? <p role="status" className="guest-data-label">{t("posts.publicLoadError")}</p> : undefined}
        groups={listGroups}
        map={(guestPreview || FILLER_MIXED || sectionHasItems("posts")) && !!floating.maps.posts}
        grid={floating.postsGrid}
        onCollapse={() => setMapView("posts", false)}
        onOpen={(id) => openPanel({ kind: "post", id })}
        onAuthor={(id) => void openAuthorPosts(id)}
        onPins={(ids) => (state.openPosts = ids)}
        paging={{
          hasOlder: !guestPreview && !!backend().posts.hasOlder?.(),
          onLoadOlder: guestPreview ? undefined : () => backend().posts.loadOlder?.() ?? Promise.resolve(),
        }}
      />

    </>
  );
}
