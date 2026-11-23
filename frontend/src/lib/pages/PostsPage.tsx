import SectionList from "#lib/components/SectionList";
import { REAL_BACKEND } from "#lib/backend/mode";
import { backend } from "#lib/backend";
import type { PublishAudience } from "#lib/backend/types";
import SectionOverview from "#lib/components/SectionOverview";
import { DEMO_TODAY, groupByNewest, groupByPlace, postDate, type ListGroup } from "#lib/list-groups";
import FilterPanel from "#lib/components/FilterPanel";
import MapBoundary from "#lib/components/MapBoundary";
import {
  Fragment,
  useEffect,
  useLayoutEffect,
  useRef,
  type ReactNode,
  type FormEvent,
} from "react";
import { useStore } from "#lib/store";
import { useAction } from "#lib/react-utils";
import Modal from "#lib/Modal";
import {
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "./page-state";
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
import { demo, ui, saveDemo, notify } from "#lib/demo";
import PostCard from "#lib/components/PostCard";
import { locationChoices, postLocation, type LocationChoice } from "#lib/post-location";
import { currentPosition } from "#lib/places";
import type { GeoPoint } from "#lib/types";
import { avatarSrc, demoPhoto, demoVideo, pictureSrc, videoOff, videoPlaceholder } from "#lib/media";
import { lazy, Suspense } from "react";
import { floating, setMapView, sortOf } from "#lib/floating";
import { knownCity } from "#lib/places";
import { personById } from "#lib/demo";
import type { MapPin } from "#lib/people-map";

// Leaflet loads only when the posts map is first shown.
const PostsMap = lazy(() => import("#lib/components/PeopleMap"));

export default function PostsPage() {
  useStore();
  const page = usePage();
  const state = useMutableState(() => ({
    filter: "all" as CircleFilter,
    visibility: "all" as PostAudienceFilter,
    composing: false,
    text: "",
    audience: "met" as PublishAudience,
    publishing: false,
    loadingOlder: false,
    image: "",
    mediaLayout: "landscape" as "landscape" | "portrait",
    locationChoice: (REAL_BACKEND ? "none" : "city") as LocationChoice,
    exactSpot: null as GeoPoint | null,
    locating: "" as "" | "finding" | "denied" | "unavailable",
    openPosts: [] as string[],
  }));
  const choices = locationChoices(demo.me);

  /** "I'm currently here": the only choice that asks for the device position. */
  async function chooseLocation(choice: LocationChoice) {
    state.locationChoice = choice;
    if (choice !== "exact" || state.exactSpot) return;
    state.locating = "finding";
    try {
      const fix = await currentPosition({ enableHighAccuracy: true, timeout: 10000, maximumAge: 60000 });
      state.exactSpot = { latitude: fix.coords.latitude, longitude: fix.coords.longitude };
      state.locating = "";
    } catch (error) {
      state.locating = (error as GeolocationPositionError)?.code === 1 ? "denied" : "unavailable";
      state.locationChoice = choices.city ? "city" : "none";
    }
  }
  const refs = useRef({}).current;
  let groups = postCircles(
    demo.posts,
    demo.people,
    demo.me,
    circleContext(demo.me),
    state.filter,
    state.visibility,
    ui.search,
  );

  // The list: nearby first (grouped by the author's city), newest (by day) or flat.
  const sort = sortOf("posts");
  const entries = groups.flatMap((group) => group.posts.map((post) => ({ post, group })));
  const listGroups: ListGroup<(typeof entries)[number]>[] =
    sort === "newest"
      ? groupByNewest(entries, ({ post }) => post.createdAt ? new Date(post.createdAt) : postDate(post.time), REAL_BACKEND ? new Date() : DEMO_TODAY)
      : groupByPlace("posts", entries, ({ group }) => (group.city ? { city: group.city } : null), circleContext(demo.me).city, ({ group }) => group.title, ({ post }) =>
          post.authorId === demo.me.id ? "you" : personById(post.authorId)?.closeFriend ? "close" : "met",
        );

  // Posts map: every visible post with a location, pinned at its stored precision.
  const showMap = !!floating.maps.posts;
  const postPins: MapPin[] = groups.flatMap((group) =>
        group.posts
          .filter((post) => post.location)
          .map((post) => {
            const author = post.authorId === "me" ? demo.me : personById(post.authorId);
            return {
              id: post.id,
              name: `${author.name}: ${post.text.slice(0, 60)}`,
              avatar: avatarSrc(author),
              source: post.location!.precision,
              place: post.location!.label,
              latitude: post.location!.latitude,
              longitude: post.location!.longitude,
            };
          }),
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
      state.composing = true;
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

  function publish(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!state.text.trim()) return;
    if (REAL_BACKEND) {
      if (state.publishing || state.locating === "finding") return;
      const location = postLocation(state.locationChoice, demo.me, state.exactSpot);
      state.publishing = true;
      void backend()
        .posts.publish({ text: state.text.trim(), audience: state.audience, location: location ?? undefined })
        .then(() => {
          state.text = "";
          state.locationChoice = "none";
          state.exactSpot = null;
          state.composing = false;
          notify("Post shared.");
        }, (error: Error) => notify(`Couldn’t share this post (${error.message}).`))
        .finally(() => { state.publishing = false; });
      return;
    }
    demo.posts.unshift({
      id: crypto.randomUUID(),
      authorId: "me",
      text: state.text.trim(),
      time: "Just now",
      audience: state.audience === "public" ? "public" : "met",
      liked: false,
      likes: 0,
      comments: [],
      ...(() => {
        const location = postLocation(state.locationChoice, demo.me, state.exactSpot);
        return location ? { location } : {};
      })(),
      ...(state.image
        ? {
            image: state.image === "video" ? demoPhoto("art") : state.image,
            ...(state.image === "video"
              ? {
                  video: demoVideo("studio-moment"),
                  mediaLayout: "portrait" as const,
                }
              : { mediaLayout: state.mediaLayout }),
            imageAlt: "Selected example image for your post",
          }
        : {}),
    });
    saveDemo();
    state.text = "";
    state.image = "";
    state.locationChoice = "city";
    state.exactSpot = null;
    state.locating = "";
    state.composing = false;
    notify("Your post has been shared in this demo.");
  }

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
            {REAL_BACKEND ? <option value="close">Posts shared with close friends</option> : null}
          </select>
        </label>
        <button
          onClick={() => (state.composing = true)}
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
      <FilterPanel section="posts" active={state.filter !== "all" || state.visibility !== "all"} onReset={() => { state.filter = "all"; state.visibility = "all"; }}>{controls()}</FilterPanel>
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
      <SectionOverview
        section="posts"
        mini={false}
        expanded={showMap}
        onCollapse={() => setMapView("posts", false)}
        listLabel="Posts by city"
        listClassName="sc-postspage page-content narrow"
        map={
          <div className="map osm" data-component="SectionMap">
            <MapBoundary>
              <Suspense fallback={null}>
                <PostsMap
                  pins={postPins}
                  center={knownCity(circleContext(demo.me).city)}
                  label="Map of posts"
                  noun="posts"
                  onOpen={(id) => (state.openPosts = [id])}
                  onOpenMany={(ids) => (state.openPosts = ids)}
                />
              </Suspense>
            </MapBoundary>
          </div>
        }
      >
        <h1 className="sc-postspage sr-only">Posts</h1>
        <SectionList
          section="posts"
          groups={listGroups}
          empty={
            <p className={["sc-postspage", "empty"].filter(Boolean).join(" ")}>
              {"No posts match your search and filters."}
            </p>
          }
        >
          {(group) => (
            <div className={["sc-postspage", "stack post-feed"].filter(Boolean).join(" ")}>
              {group.items.map(({ post }) => (
                <div
                  key={post.id}
                  data-post-id={post.id}
                  data-author-id={post.authorId}
                  className={["sc-postspage", "post-entry"].filter(Boolean).join(" ")}
                >
                  <PostCard post={post} onAuthor={(id) => openPanel({ kind: "profile", id })}></PostCard>
                </div>
              ))}
            </div>
          )}
        </SectionList>
        {backend().posts.hasOlder?.() ? (
          <button className="button outline" disabled={state.loadingOlder} onClick={() => {
            state.loadingOlder = true;
            void backend().posts.loadOlder?.()
              .catch((error: Error) => notify(error.message))
              .finally(() => { state.loadingOlder = false; });
          }}>Load older posts</button>
        ) : null}
      </SectionOverview>
      {state.composing ? (
        <>
          <Modal
            aria-label={"Create a post"}
            onClose={() => (state.composing = false)}
            className={["sc-postspage", "modal"].filter(Boolean).join(" ")}
          >
            <button
              aria-label={"Close post composer"}
              onClick={() => (state.composing = false)}
              className={["sc-postspage", "close"].filter(Boolean).join(" ")}
            >
              {"×"}
            </button>
            <span
              className={["sc-postspage", "eyebrow"].filter(Boolean).join(" ")}
            >
              {"A MOMENT WORTH SHARING"}
            </span>
            <h2 className={["sc-postspage"].filter(Boolean).join(" ")}>
              {"What’s on your mind?"}
            </h2>
            <form
              onSubmit={publish}
              className={["sc-postspage", "form-grid"]
                .filter(Boolean)
                .join(" ")}
            >
              <label className={["sc-postspage"].filter(Boolean).join(" ")}>
                <span
                  className={["sc-postspage", "sr-only"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {"Your post"}
                </span>
                <textarea
                  placeholder={"A thought, a small win, or an invitation…"}
                  required
                  maxLength={5000}
                  value={state.text}
                  onChange={(event) => {
                    state.text = event.currentTarget.value;
                  }}
                  className={["sc-postspage"].filter(Boolean).join(" ")}
                ></textarea>
              </label>
              <label className={["sc-postspage"].filter(Boolean).join(" ")}>
                {"Share with"}
                <select
                  value={state.audience}
                  onChange={(event) => {
                    state.audience = event.currentTarget.value as PublishAudience;
                  }}
                  className={["sc-postspage"].filter(Boolean).join(" ")}
                >
                  <option
                    value={"met"}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"People I have met"}
                  </option>
                  <option
                    value={"public"}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"Everyone"}
                  </option>
                  {REAL_BACKEND ? <option value="close">Close friends</option> : null}
                </select>
              </label>
              <fieldset className="sc-postspage post-location-choice">
                <legend className="sc-postspage">Location</legend>
                {(
                  [
                    ["city", choices.city ? `City · ${choices.city.label}` : "City", !choices.city],
                    ["country", choices.country ? `Country · ${choices.country.label}` : "Country", !choices.country],
                    ["exact", "Specific location · I’m currently here", false],
                    ["none", "None", false],
                  ] as [LocationChoice, string, boolean][]
                ).map(([value, label, disabled]) => (
                  <label key={value} className="sc-postspage">
                    <input
                      type="radio"
                      name="post-location"
                      value={value}
                      disabled={disabled}
                      checked={state.locationChoice === value}
                      onChange={() => void chooseLocation(value)}
                    />
                    <span>{label}</span>
                  </label>
                ))}
                <small className="sc-postspage" role="status">
                  {state.locating === "finding"
                    ? "Finding where you are…"
                    : state.locating === "denied"
                      ? "Location is off, so the city is used instead."
                      : state.locating === "unavailable"
                        ? "Your location isn’t available, so the city is used instead."
                        : state.locationChoice === "exact"
                          ? "Only people who can see this post see the exact spot."
                          : state.locationChoice === "none"
                            ? "No location is saved with this post."
                            : "Only the centre of the place is saved, never where you are."}
                </small>
              </fieldset>
              {!REAL_BACKEND ? <label className={["sc-postspage"].filter(Boolean).join(" ")}>
                {"Example media (optional)"}
                <select
                  value={state.image}
                  onChange={(event) => {
                    state.image = event.currentTarget.value;
                  }}
                  className={["sc-postspage"].filter(Boolean).join(" ")}
                >
                  <option
                    value={""}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"Text only"}
                  </option>
                  <option
                    value={demoPhoto("craft")}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"Crafting together"}
                  </option>
                  <option
                    value={demoPhoto("garden")}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"In the garden"}
                  </option>
                  <option
                    value={demoPhoto("art")}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"Creative afternoon"}
                  </option>
                  <option
                    value={"video"}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"Studio moment · video"}
                  </option>
                </select>
              </label> : null}
              {state.image && state.image !== "video" ? (
                <>
                  <label className={["sc-postspage"].filter(Boolean).join(" ")}>
                    {"Photo layout"}
                    <select
                      value={state.mediaLayout}
                      onChange={(event) => {
                        state.mediaLayout = event.currentTarget.value as
                          "landscape" | "portrait";
                      }}
                      className={["sc-postspage"].filter(Boolean).join(" ")}
                    >
                      <option
                        value={"landscape"}
                        className={["sc-postspage"].filter(Boolean).join(" ")}
                      >
                        {"Landscape"}
                      </option>
                      <option
                        value={"portrait"}
                        className={["sc-postspage"].filter(Boolean).join(" ")}
                      >
                        {"Portrait"}
                      </option>
                    </select>
                  </label>
                  <img
                    src={pictureSrc(`compose/${state.image.replace(/^.*\//, "").replace(/\.[a-z0-9]+$/i, "")}`, state.image, state.mediaLayout)}
                    alt={"Selected example"}
                    className={["sc-postspage", "selected-photo"]
                      .filter(Boolean)
                      .join(" ")}
                  />
                </>
              ) : (
                <>
                  {state.image === "video" ? (
                    videoOff(demoVideo("studio-moment")) ? (
                      <img
                        src={videoPlaceholder("compose/studio-moment", "portrait")}
                        alt={"Selected studio video"}
                        className={["sc-postspage", "selected-photo"]
                          .filter(Boolean)
                          .join(" ")}
                      />
                    ) : (
                    <>
                      <video
                        src={demoVideo("studio-moment")}
                        controls
                        muted
                        playsInline
                        aria-label={"Selected studio video"}
                        className={["sc-postspage", "selected-photo"]
                          .filter(Boolean)
                          .join(" ")}
                      ></video>
                    </>
                    )
                  ) : null}
                </>
              )}
              <button
                disabled={!state.text.trim() || state.publishing || state.locating === "finding"}
                className={["sc-postspage", "button primary"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Share post"}
              </button>
              <small className={["sc-postspage"].filter(Boolean).join(" ")}>
                {"Demo only · saved in this browser."}
              </small>
            </form>
          </Modal>
        </>
      ) : null}
    </>
  );
}
