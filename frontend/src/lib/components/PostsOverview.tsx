import { postCreatedAt } from "#lib/post-time";
import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { circleContext } from "#lib/circles";
import { demo, personById, ui } from "#lib/demo";
import { knownCity } from "#lib/places";
import { avatarSrc } from "#lib/media";
import type { ListGroup } from "#lib/list-groups";
import type { Post } from "#lib/types";
import type { MapPin } from "#lib/people-map";
import PostCard from "./PostCard";
import PostGrid, { hasPostMedia } from "./PostGrid";
import PostMediaViewer from "./PostMediaViewer";
import SectionOverview from "./SectionOverview";
import SectionList from "./SectionList";
// Bundle the map with the app so opening it never depends on a lazy chunk whose
// failed import would remain cached for the lifetime of the page.
import PostsMap from "./PeopleMap";
import MapBoundary from "./MapBoundary";
import type { ownPostTarget } from "#lib/own-post-route";
import "./PostsOverview.css";

interface Props {
  groups: ListGroup<Post>[];
  map: boolean;
  grid: boolean;
  dummy?: boolean;
  profile?: boolean;
  query?: string;
  empty?: ReactNode;
  pinned?: Post;
  notice?: ReactNode;
  footer?: ReactNode;
  target?: ReturnType<typeof ownPostTarget>;
  onCollapse: () => void;
  onOpen: (id: string) => void;
  onAuthor: (id: string) => void;
  onPins?: (ids: string[]) => void;
}

export default function PostsOverview({
  groups, map, grid, dummy, profile = false, query, empty, footer, target, pinned, notice, onCollapse, onOpen, onAuthor, onPins,
}: Props) {
  const listId = useId();
  const [mediaId, setMediaId] = useState<string | null>(null);
  const targetNode = useRef<HTMLDivElement>(null);
  const [highlight, setHighlight] = useState(false);
  const targetId = target?.id;
  const targetComments = target?.comments;
  const targetAvailable = !!targetId && groups.some(({ items }) => items.some((post) => post.id === targetId));
  useEffect(() => {
    if (!targetAvailable) return;
    let timer: number;
    const frame = requestAnimationFrame(() => {
      const node = targetNode.current;
      if (!node) return;
      node.scrollIntoView({ behavior: "instant", block: "start" });
      node.focus({ preventScroll: true });
      setHighlight(true);
      timer = window.setTimeout(() => setHighlight(false), 2400);
    });
    return () => {
      cancelAnimationFrame(frame);
      window.clearTimeout(timer);
      setHighlight(false);
    };
  }, [targetAvailable, targetId, targetComments]);
  const pins: MapPin[] = [...(pinned ? [pinned] : []), ...groups.flatMap(({ items }) => items)].flatMap((post) => {
    if (!post.location) return [];
    const author = personById(post.authorId);
    return [{
      id: post.id,
      name: `${author.name}: ${post.text.slice(0, 60)}`,
      avatar: avatarSrc(author),
      source: post.location.precision,
      created: postCreatedAt(post),
      latest: post.id === pinned?.id,
      place: post.location.label,
      latitude: post.location.latitude,
      longitude: post.location.longitude,
    }];
  });
  const visibleGroups = grid ? groups
    .map((group) => ({ ...group, items: group.items.filter(hasPostMedia) }))
    .filter((group) => group.items.length) : groups;
  if (grid && pinned) {
    if (visibleGroups.length) {
      visibleGroups[0] = { ...visibleGroups[0], items: [pinned, ...visibleGroups[0].items] };
    } else {
      visibleGroups.push({ key: "latest", heading: null, items: [pinned] });
    }
  }
  const media = mediaId ? [
    ...(!grid && pinned && hasPostMedia(pinned) ? [pinned] : []),
    ...visibleGroups.flatMap((group) => group.items.filter(hasPostMedia)),
  ] : [];
  const mediaIndex = media.findIndex((post) => post.id === mediaId);
  const post = media[mediaIndex];
  const closeMedia = () => setMediaId(null);

  return (
    <SectionOverview
      section="posts"
      mini={false}
      inProfile={profile}
      expanded={map}
      onCollapse={onCollapse}
      listLabel={profile ? "Profile posts" : "Posts by city"}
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
              label="Map of posts"
              noun="posts"
              onOpen={onPins ? (id) => onPins([id]) : onOpen}
              onOpenMany={onPins}
            />
          </MapBoundary>
        </div>
      }
    >
      {target && !targetAvailable ? <p role="status" className="empty">This post isn’t available on this device.</p> : null}
      {pinned && !grid && <div key={pinned.id} className="sc-postspage post-entry latest-own-post"
        data-pinned-post data-post-id={pinned.id} data-author-id={pinned.authorId}
        data-post-highlight={pinned.id === ui.publishedPostId || undefined}>
        <p className="latest-own-label">Your latest post</p>
        <PostCard post={pinned} query={query} onAuthor={onAuthor} onMediaOpen={() => setMediaId(pinned.id)} />
      </div>}
      {notice}
      <div className="posts-view-transition" key={grid ? "grid" : "list"} data-post-view={grid ? "grid" : "list"}>
        <SectionList
          section="posts"
          idPrefix={listId}
          groups={visibleGroups}
          empty={empty ?? <p className="empty">{grid ? "No media posts match your filters." : "No posts match your search and filters."}</p>}
        >
          {({ items }) => grid ? (
            <PostGrid posts={items} dummy={dummy} latestId={pinned?.id} onOpen={(item) => hasPostMedia(item) ? setMediaId(item.id) : onOpen(item.id)} />
          ) : (
            <div className="sc-postspage stack post-feed">
              {items.map((post) => (
                <div key={post.id} data-post-id={post.id} data-author-id={post.authorId} className="sc-postspage post-entry"
                  ref={post.id === targetId ? targetNode : undefined}
                  tabIndex={post.id === targetId ? -1 : undefined}
                  data-own-post-target={post.id === targetId || undefined}
                  data-post-highlight={(post.id === targetId && highlight) || post.id === ui.publishedPostId || undefined}>
                  <PostCard key={post.id === targetId && targetComments ? "comments" : "post"}
                    post={post} query={query} dummy={dummy} onAuthor={onAuthor} onMediaOpen={() => setMediaId(post.id)}
                    startsWithComments={post.id === targetId && targetComments} />
                </div>
              ))}
            </div>
          )}
        </SectionList>
      </div>
      {footer}
      {post ? (
        <PostMediaViewer
          post={post}
          dummy={dummy}
          query={query}
          onClose={closeMedia}
          onAuthor={onAuthor}
          previousPost={media[mediaIndex - 1]}
          nextPost={media[mediaIndex + 1]}
          onPrevious={mediaIndex > 0 ? () => setMediaId(media[mediaIndex - 1].id) : undefined}
          onNext={mediaIndex + 1 < media.length ? () => setMediaId(media[mediaIndex + 1].id) : undefined}
          onViewPost={grid ? () => { closeMedia(); onOpen(post.id); } : undefined}
        />
      ) : null}
    </SectionOverview>
  );
}
