import { postGatherings } from "#lib/post-gatherings";
import { postCreatedAt } from "#lib/post-time";
import { reducedMotion } from "#lib/motion";
import { Fragment, useEffect, useId, useRef, useState, type ReactNode } from "react";
import { circleContext } from "#lib/circles";
import { REAL_BACKEND } from "#lib/backend/mode";
import { fillerEvents, fillerPeople, fillerSpaces, withFiller } from "#lib/demo-filler";
import { demo, notify, personById, ui } from "#lib/demo";
import { knownCity } from "#lib/places";
import { avatarSrc } from "#lib/media";
import { openPanel } from "#lib/panels";
import { postMedia } from "#lib/demo-post-store";
import { postHasAi } from "#lib/post-ai";
import { prefetchImages, useWindowing, type Windowing } from "#lib/windowing";
import type { ListGroup } from "#lib/list-groups";
import { uniqueFeedGroups } from "#lib/feed-groups";
import type { Person, Post } from "#lib/types";
import type { MapPin } from "#lib/people-map";
import { REFINED } from "#lib/refined";
import PostCard, { feedImageSrc } from "./PostCard";
import PostGrid, { gridImageSrc, hasPostMedia } from "./PostGrid";
import PostMediaViewer from "./PostMediaViewer";
import PostSheet from "./PostSheet";
import { LatestOwnGrid, LatestOwnRow } from "./LatestOwnPost";
import SectionOverview from "./SectionOverview";
import SectionList from "./SectionList";
import AroundYou, { aroundYouPicks } from "./AroundYou";
// Bundle the map with the app so opening it never depends on a lazy chunk whose
// failed import would remain cached for the lifetime of the page.
import PostsMap from "./PeopleMap";
import MapBoundary from "./MapBoundary";
import type { ownPostTarget } from "#lib/own-post-route";
import { hiddenAiText, setHideAiMedia } from "#lib/ai-filter";
import { AiLabel } from "./MediaBadges";
import { clearPostMapFocus, focusFor, PostListScopeContext, type PostListScope } from "#lib/post-place";
import { useStore } from "#lib/store";
import "./PostsOverview.css";
import { t } from "#lib/i18n";

/**
 * No infinite scroll (owner rule): the feed shows `pageSize` posts, then a break with people,
 * events and spaces nearby and a "Show more posts" button. The next posts render only after a
 * tap; when the loaded posts run out, the tap also loads older ones from the backend.
 */
export interface PostsPaging {
  pageSize?: number;
  /** The backend has older posts than the loaded ones. */
  hasOlder?: boolean;
  onLoadOlder?: () => Promise<void>;
}

interface Props {
  groups: ListGroup<Post>[];
  map: boolean;
  grid: boolean;
  dummy?: boolean;
  publicAuthors?: ReadonlyMap<string, Person>;
  profile?: boolean;
  query?: string;
  empty?: ReactNode;
  /** The latest own post: a compact row above the list (list view). */
  pinned?: Post;
  /** The latest own media posts, newest first: one row above the grid (grid view). */
  ownMedia?: Post[];
  /** Which list this is; a tapped post place opens this list's own map (post-place.ts). */
  scope?: PostListScope;
  /** Shown above the pinned latest own post (the feed: a post opened by share link). */
  top?: ReactNode;
  /** Posts the "Hide AI-generated media" filter took out of this list (lib/ai-filter.ts). */
  aiHidden?: number;
  /** The pinned latest own post has AI media and the filter is on: shown collapsed, not hidden. */
  pinnedCollapsed?: boolean;
  notice?: ReactNode;
  /** The main feed: page the posts with the "Around you" break (profiles list everything). */
  paging?: PostsPaging;
  target?: ReturnType<typeof ownPostTarget>;
  onCollapse: () => void;
  onOpen: (id: string) => void;
  onAuthor: (id: string) => void;
  onPins?: (ids: string[]) => void;
}

interface Chunk { start: number; items: Post[] }

/** Split a group's items where the global position reaches a page boundary. */
function chunksOf(items: Post[], start: number, pageSize: number): Chunk[] {
  const chunks: Chunk[] = [];
  let current: Chunk = { start, items: [] };
  items.forEach((post, index) => {
    current.items.push(post);
    if ((start + index + 1) % pageSize === 0) {
      chunks.push(current);
      current = { start: start + index + 1, items: [] };
    }
  });
  if (current.items.length) chunks.push(current);
  return chunks;
}

export default function PostsOverview({
  groups, map, grid, dummy, profile = false, query, empty, paging, target, pinned, ownMedia = [], notice, onCollapse, onOpen, onAuthor, onPins,
  scope = "feed", aiHidden = 0, pinnedCollapsed = false, top, publicAuthors,
}: Props) {
  useStore();
  const listId = useId();
  const listRoot = useRef<HTMLDivElement>(null);
  const [mediaId, setMediaId] = useState<string | null>(null);
  const [initialAttachment, setInitialAttachment] = useState(0);
  const [highlight, setHighlight] = useState(false);
  const [showPinned, setShowPinned] = useState(false);
  const [openText, setOpenText] = useState<string>();
  const pageSize = Math.max(1, paging?.pageSize ?? 10);
  const [limit, setLimit] = useState(pageSize);
  const [loadingMore, setLoadingMore] = useState(false);
  const [reveal, setReveal] = useState<number | null>(null);
  const targetId = target?.id;
  const targetComments = target?.comments;
  const targetAvailable = !!targetId && groups.some(({ items }) => items.some((post) => post.id === targetId));

  const focus = focusFor(scope);
  // Back to the list (the list/grid button or the map's close): the tapped post is in view again.
  const lastFocus = useRef<string>("");
  if (focus?.id) lastFocus.current = focus.id;
  const wasMap = useRef(map);
  useEffect(() => {
    if (wasMap.current && !map && lastFocus.current) {
      const id = lastFocus.current;
      lastFocus.current = "";
      requestAnimationFrame(() => {
        const node = listRoot.current?.querySelector<HTMLElement>(`[data-post-id="${CSS.escape(id)}"]`)
          ?? document.querySelector<HTMLElement>(`[data-post-id="${CSS.escape(id)}"]`);
        const box = node?.getBoundingClientRect();
        if (node && box && (box.bottom < 0 || box.top > innerHeight)) node.scrollIntoView({ block: "center", behavior: "instant" });
      });
      if (focusFor(scope)) clearPostMapFocus();
    }
    wasMap.current = map;
  }, [map]);
  const listed = [...(pinned ? [pinned] : []), ...groups.flatMap(({ items }) => items)];
  // The tapped post always gets its pin, even where this map would not list it otherwise.
  const focusedPost = focus?.post && !listed.some((post) => post.id === focus.id) ? [focus.post] : [];
  const pins: MapPin[] = [...listed, ...focusedPost].flatMap((post) => {
    if (!post.location) return [];
    const author = publicAuthors?.get(post.authorId) ?? personById(post.authorId);
    return [{
      id: post.id,
      name: `${author.name}: ${post.text.slice(0, 60)}`,
      avatar: avatarSrc(author),
      source: post.location.precision,
      created: postCreatedAt(post),
      latest: post.id === pinned?.id,
      highlight: post.id === focus?.id,
      place: post.location.label,
      latitude: post.location.latitude,
      longitude: post.location.longitude,
    }];
  });
  // Each post once and unique group keys (lib/feed-groups.ts): the rows are keyed by them.
  const visibleGroups = uniqueFeedGroups(grid ? groups
    .map((group) => ({ ...group, items: group.items.filter(hasPostMedia) }))
    .filter((group) => group.items.length) : groups);

  // Paging: the first `limit` posts across the groups (a deep-link target always fits in).
  const ordered = visibleGroups.flatMap((group) => group.items);
  const targetIndex = targetId ? ordered.findIndex((post) => post.id === targetId) : -1;
  const shownLimit = !paging ? Infinity : Math.max(limit, targetIndex >= 0 ? Math.ceil((targetIndex + 1) / pageSize) * pageSize : 0);
  const pagedGroups: ListGroup<Post>[] = [];
  const starts = new Map<string, number>();
  let shownCount = 0;
  for (const group of visibleGroups) {
    if (shownCount >= shownLimit) break;
    const items = group.items.slice(0, shownLimit - shownCount);
    starts.set(group.key, shownCount);
    pagedGroups.push(items.length === group.items.length ? group : { ...group, items });
    shownCount += items.length;
  }
  const shownPosts = ordered.slice(0, shownCount);
  const hasMore = !!paging && (ordered.length > shownCount || !!paging.hasOlder);
  const revealId = reveal !== null ? ordered[reveal]?.id : undefined;

  const windowing = useWindowing({ keep: [targetId, revealId, mediaId ?? undefined], syncKey: `${grid}:${map}` });

  useEffect(() => {
    if (!targetAvailable) return;
    let timer: number;
    let follow = 0;
    const frame = requestAnimationFrame(() => {
      const node = listRoot.current?.querySelector<HTMLElement>("[data-own-post-target]");
      if (!node) return;
      node.scrollIntoView({ behavior: "instant", block: "start" });
      node.focus({ preventScroll: true });
      setHighlight(true);
      timer = window.setTimeout(() => setHighlight(false), 2400);
      // Posts above the target render once it is in view and may differ from their estimate:
      // keep the target where it landed for the next few frames.
      const landed = node.getBoundingClientRect().top;
      let frames = 0;
      const realign = () => {
        if (Math.abs(node.getBoundingClientRect().top - landed) > 1) node.scrollIntoView({ behavior: "instant", block: "start" });
        if (++frames < 12) follow = requestAnimationFrame(realign);
      };
      follow = requestAnimationFrame(realign);
    });
    return () => {
      cancelAnimationFrame(frame);
      cancelAnimationFrame(follow);
      window.clearTimeout(timer);
      setHighlight(false);
    };
  }, [targetAvailable, targetId, targetComments]);

  // After "Show more posts": focus the first new post (the button itself is gone).
  const focusReveal = useRef(false);
  useEffect(() => {
    if (!focusReveal.current || !revealId) return;
    focusReveal.current = false;
    listRoot.current?.querySelector<HTMLElement>(`[data-post-id="${CSS.escape(revealId)}"]`)?.focus({ preventScroll: true });
  }, [revealId]);

  // Fetch and decode the next few images before they scroll in, including the ones behind the button.
  useEffect(() => {
    let last = -1;
    shownPosts.forEach((item, index) => { if (windowing.shown(item.id)) last = index; });
    const upcoming = [...shownPosts.slice(last + 1, last + 5), ...(hasMore ? ordered.slice(shownCount, shownCount + 4) : [])];
    prefetchImages(upcoming
      .filter((item) => postMedia(item).length || item.image)
      .map((item) => grid ? gridImageSrc(item) : feedImageSrc(item)));
  });

  async function showMore() {
    const next = (Number.isFinite(shownLimit) ? shownLimit : limit) + pageSize;
    const first = shownCount;
    if (ordered.length < next && paging?.hasOlder && paging.onLoadOlder) {
      setLoadingMore(true);
      try {
        await paging.onLoadOlder();
      } catch (error) {
        notify(error instanceof Error ? error.message : t("posts.loadMoreError"));
      } finally {
        setLoadingMore(false);
      }
    }
    focusReveal.current = true;
    setLimit(next);
    setReveal(first);
  }

  // Match feed order across the latest own row and the groups that follow it.
  const ownViewed = grid ? ownMedia : pinned ? [pinned] : [];
  const media = [...ownViewed, ...ordered];
  const mediaIndex = media.findIndex((item) => item.id === mediaId);
  const post = media[mediaIndex];
  // Closing the viewer leaves the list on the post last viewed; past the last one, on what follows
  // it (the "Around you" break and "Show more posts") (owner, 29 Nov 2026).
  const afterClose = useRef<"post" | "end">("post");
  const closeMedia = () => {
    const id = mediaId;
    afterClose.current = "post";
    setMediaId(null);
    setInitialAttachment(0);
    if (!id) return;
    requestAnimationFrame(() => requestAnimationFrame(() => {
      const root = listRoot.current;
      const node = root?.querySelector<HTMLElement>(`[data-post-id="${CSS.escape(id)}"]`);
      if (afterClose.current === "end") {
        const after = [...(root?.parentElement ?? document).querySelectorAll<HTMLElement>('[data-component="AroundYou"], .posts-more')]
          .find((element) => !node || !!(node.compareDocumentPosition(element) & Node.DOCUMENT_POSITION_FOLLOWING));
        (after ?? node)?.scrollIntoView({ block: after ? "start" : "center", behavior: reducedMotion() ? "instant" : "smooth" });
        return;
      }
      const box = node?.getBoundingClientRect();
      if (node && box && (box.top < 0 || box.bottom > innerHeight)) node.scrollIntoView({ block: "center", behavior: "instant" });
    }));
  };

  const moreButton = hasMore ? (
    <div className="posts-more" data-component="PostsOverview">
      <button type="button" className="button outline posts-more-button" disabled={loadingMore} aria-busy={loadingMore || undefined} onClick={() => void showMore()}>
        {t(loadingMore ? "posts.loadingPosts" : "posts.showMorePosts")}
      </button>
    </div>
  ) : null;
  const here = circleContext(demo.me).city;
  const pageBreak = (end: number) => {
    // A break only where more posts follow (on screen, or behind the button).
    if (end >= shownCount && !hasMore) return null;
    const block = end / pageSize - 1;
    return (
      <Fragment key={`break-${end}`}>
        <AroundYou
          {...aroundYouPicks({ me: demo.me, city: here,
            // Fixture people still explain connection circles. Live gathering recommendations use the catalog.
            people: REAL_BACKEND ? withFiller(demo.people.filter((person) => person.id.startsWith("acct:")), fillerPeople) : demo.people,
            events: REAL_BACKEND ? demo.events.filter(event => !!event.body && (!dummy || event.audience === "public")) : withFiller(demo.events, fillerEvents),
            spaces: REAL_BACKEND ? demo.spaces.filter(space => space.live) : withFiller(demo.spaces, fillerSpaces) }, block)}
          dummy={dummy}
          onPerson={onAuthor}
          onEvent={(id) => void openPanel({ kind: "event", id })}
          onSpace={(id) => void openPanel({ kind: "space", id })}
        />
        {end >= shownCount ? moreButton : null}
      </Fragment>
    );
  };
  const endsAtBreak = !!paging && shownCount > 0 && shownCount % pageSize === 0;

  const entry = (item: Post, windowed: Windowing) => {
    const shown = windowed.shown(item.id);
    const measured = windowed.height(item.id);
    return (
      <div key={item.id} ref={windowed.ref(item.id)} data-post-id={item.id} data-author-id={item.authorId} className="sc-postspage post-entry"
        tabIndex={item.id === targetId || item.id === revealId ? -1 : undefined}
        data-windowed={shown ? undefined : "placeholder"}
        style={!shown && measured ? { height: measured } : undefined}
        data-own-post-target={item.id === targetId || undefined}
        data-post-highlight={(item.id === targetId && highlight) || item.id === ui.publishedPostId || undefined}>
        {shown ? (
          <PostCard key={item.id === targetId && targetComments ? "comments" : "post"}
            post={item} query={query} dummy={dummy} author={publicAuthors?.get(item.authorId)} guestPublic={publicAuthors?.has(item.authorId)} onAuthor={onAuthor} onMediaOpen={(index) => { setInitialAttachment(index); setMediaId(item.id); }}
            startsWithComments={item.id === targetId && targetComments} />
        ) : measured ? null : <PostEstimate post={item} width={windowed.width()} />}
      </div>
    );
  };

  return (
    <PostListScopeContext.Provider value={scope}>
    <SectionOverview
      section="posts"
      mini={false}
      inProfile={profile}
      expanded={map}
      onCollapse={() => { if (focus) clearPostMapFocus(); onCollapse(); }}
      listLabel={t(profile ? "posts.listProfilePosts" : "posts.listByCity")}
      listClassName={profile
        ? `profile-posts-content posts-view-width${grid ? "" : " posts-list-width"}`
        : `sc-postspage page-content posts-view-content section-card-width posts-view-width${grid ? "" : " posts-list-width"}`}
      map={
        <div className="map osm" data-component="SectionMap">
          <MapBoundary autoRetry={map}>
            <PostsMap
              active={map}
              pins={pins}
              center={profile ? undefined : knownCity(circleContext(demo.me).city)}
              label={t("posts.mapOfPosts")}
              noun="posts"
              onOpen={onPins ? (id) => onPins([id]) : onOpen}
              onOpenMany={onPins}
              focus={focus ? { latitude: focus.latitude, longitude: focus.longitude, stamp: focus.stamp } : null}
            />
          </MapBoundary>
        </div>
      }
    >
      {target && !targetAvailable ? <p role="status" className="empty">{t("posts.targetUnavailable")}</p> : null}
      {top}
      {pinned && !grid ? <LatestOwnRow key={pinned.id} post={pinned} covered={openText === pinned.id || mediaId === pinned.id}
        collapsed={pinnedCollapsed && !showPinned ? (
          <div className="latest-own-collapsed" data-pinned-collapsed data-pinned-post data-post-id={pinned.id}>
            <AiLabel />
            <span>{t("posts.pinnedAiHidden")}</span>
            <button type="button" className="text-button" onClick={() => setShowPinned(true)}>{t("posts.showPost")}</button>
          </div>
        ) : undefined}
        onAuthor={onAuthor}
        onOpen={() => hasPostMedia(pinned) ? setMediaId(pinned.id) : setOpenText(pinned.id)} /> : null}
      {grid ? <LatestOwnGrid posts={ownMedia} dummy={dummy} onOpen={(item) => setMediaId(item.id)} /> : null}
      {notice}
      {aiHidden > 0 ? (
        <p className="ai-hidden-note" role="status" data-ai-hidden={aiHidden}>
          {hiddenAiText(aiHidden)}{" "}
          <button type="button" className="text-button" onClick={() => setHideAiMedia(false)}>{t("posts.showThem")}</button>
        </p>
      ) : null}
      <div ref={listRoot} className="posts-view-transition" key={grid ? "grid" : "list"} data-post-view={grid ? "grid" : "list"}>
        <SectionList
          section="posts"
          idPrefix={listId}
          groups={pagedGroups}
          empty={empty ?? <p className="empty">{t(query?.trim() ? (grid ? "posts.noMediaMatch" : "posts.noPostsMatch") : (grid ? "posts.emptyMedia" : "posts.emptyFeed"))}</p>}
        >
          {(group) => chunksOf(group.items, starts.get(group.key) ?? 0, paging ? pageSize : Infinity).map((chunk) => {
            const end = chunk.start + chunk.items.length;
            return (
              <Fragment key={chunk.start}>
                {grid ? (
                  <PostGrid posts={chunk.items} dummy={dummy} windowing={windowing}
                    onOpen={(item) => hasPostMedia(item) ? setMediaId(item.id) : onOpen(item.id)} />
                ) : (
                  <div className="sc-postspage stack post-feed">
                    {chunk.items.map((item) => entry(item, windowing))}
                  </div>
                )}
                {paging && end % pageSize === 0 ? pageBreak(end) : null}
              </Fragment>
            );
          })}
        </SectionList>
      </div>
      {!endsAtBreak ? moreButton : null}
      {pinned && openText === pinned.id && (
        <PostSheet label={t("posts.yourLatestPost")} onClose={() => setOpenText(undefined)}
          onNext={ordered[0] ? () => { setOpenText(undefined); setMediaId(ordered[0].id); } : undefined}>
          <div data-own-post-open={pinned.id}>
            <PostCard post={pinned} query={query} onAuthor={(id) => { setOpenText(undefined); onAuthor(id); }} startsWithComments />
          </div>
        </PostSheet>
      )}
      {post ? (
        <PostMediaViewer
          post={post}
          initialAttachment={initialAttachment}
          author={publicAuthors?.get(post.authorId)}
          guestPublic={publicAuthors?.has(post.authorId)}
          dummy={dummy || post.dummy}
          query={query}
          onClose={closeMedia}
          onAuthor={onAuthor}
          previousPost={media[mediaIndex - 1]}
          nextPost={media[mediaIndex + 1]}
          onPrevious={mediaIndex > 0 ? () => setMediaId(media[mediaIndex - 1].id) : undefined}
          onNext={mediaIndex + 1 < media.length ? () => setMediaId(media[mediaIndex + 1].id) : undefined}
          onEnd={() => { afterClose.current = "end"; }}
          onViewPost={grid ? () => { closeMedia(); onOpen(post.id); } : undefined}
        />
      ) : null}
    </SectionOverview>
    </PostListScopeContext.Provider>
  );
}

/**
 * The space a post card will take before it first renders: header, a text estimate, the media
 * box at its real (or the layout's) aspect ratio, and the footer. Once rendered, the measured
 * height replaces it.
 */
function PostEstimate({ post, width = 362 }: { post: Post; width?: number }) {
  const attachments = postMedia(post);
  const first = attachments[0];
  // About 9px per character at the card text size, 38px of text padding.
  const perLine = Math.max(16, Math.floor(REFINED ? (width - 32) / 8.5 : (width - 38) / 9));
  const lines = postGatherings(post.text).text.split("\n").reduce((sum, line) => sum + Math.max(1, Math.ceil(line.length / perLine)), 0);
  // Wide cards (desktop) have a taller header, more text padding and a taller footer (measured).
  const wide = width > 600;
  const lineHeight = wide ? 22.4 : 20;
  const media = !!(first || post.image || post.video);
  const portrait = first ? first.height > first.width : post.mediaLayout === "portrait";
  // Refined: the 60px header, 24px lines between 12px paddings and the 60px footer, on every width.
  const above = REFINED ? 72 + (lines ? 12 : 0) + lines * 24 : (wide ? 91 : 78) + lines * lineHeight;
  const below = REFINED ? (media ? 60 : 54) : wide ? 56 : 50;
  return (
    <div className="post-estimate" aria-hidden="true" data-component="PostsOverview"
      style={{ paddingTop: above, paddingBottom: (postHasAi(post) ? 30 : 0) + below }}>
      {media ? <div className={`post-estimate-media${portrait ? " portrait" : ""}`}
        style={attachments.length > 1 ? { aspectRatio: `2 / ${Math.ceil(attachments.length / 2)}` } : first ? { aspectRatio: `${first.width} / ${first.height}` } : undefined} /> : null}
    </div>
  );
}
