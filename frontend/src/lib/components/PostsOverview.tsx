import { useId, useState, type ReactNode } from "react";
import { circleContext } from "#lib/circles";
import { demo, personById } from "#lib/demo";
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
import "./PostsOverview.css";

interface Props {
  groups: ListGroup<Post>[];
  map: boolean;
  grid: boolean;
  profile?: boolean;
  query?: string;
  empty?: ReactNode;
  footer?: ReactNode;
  onCollapse: () => void;
  onOpen: (id: string) => void;
  onAuthor: (id: string) => void;
  onPins?: (ids: string[]) => void;
}

export default function PostsOverview({
  groups, map, grid, profile = false, query, empty, footer, onCollapse, onOpen, onAuthor, onPins,
}: Props) {
  const listId = useId();
  const [mediaId, setMediaId] = useState<string | null>(null);
  const pins: MapPin[] = groups.flatMap(({ items }) => items.flatMap((post) => {
    if (!post.location) return [];
    const author = personById(post.authorId);
    return [{
      id: post.id,
      name: `${author.name}: ${post.text.slice(0, 60)}`,
      avatar: avatarSrc(author),
      source: post.location.precision,
      place: post.location.label,
      latitude: post.location.latitude,
      longitude: post.location.longitude,
    }];
  }));
  const visibleGroups = grid ? groups
    .map((group) => ({ ...group, items: group.items.filter(hasPostMedia) }))
    .filter((group) => group.items.length) : groups;
  const media = mediaId ? visibleGroups.flatMap((group) => group.items.filter(hasPostMedia)) : [];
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
      <div className="posts-view-transition" key={grid ? "grid" : "list"} data-post-view={grid ? "grid" : "list"}>
        <SectionList
          section="posts"
          idPrefix={listId}
          groups={visibleGroups}
          empty={empty ?? <p className="empty">{grid ? "No media posts match your filters." : "No posts match your search and filters."}</p>}
        >
          {({ items }) => grid ? (
            <PostGrid posts={items} onOpen={(item) => setMediaId(item.id)} />
          ) : (
            <div className="sc-postspage stack post-feed">
              {items.map((post) => (
                <div key={post.id} data-post-id={post.id} data-author-id={post.authorId} className="sc-postspage post-entry">
                  <PostCard post={post} query={query} onAuthor={onAuthor} onMediaOpen={() => setMediaId(post.id)} />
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
          query={query}
          onClose={closeMedia}
          onAuthor={onAuthor}
          onPrevious={mediaIndex > 0 ? () => setMediaId(media[mediaIndex - 1].id) : undefined}
          onNext={mediaIndex + 1 < media.length ? () => setMediaId(media[mediaIndex + 1].id) : undefined}
          onViewPost={grid ? () => { closeMedia(); onOpen(post.id); } : undefined}
        />
      ) : null}
    </SectionOverview>
  );
}
