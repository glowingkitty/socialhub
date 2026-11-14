import FilterPanel from "#lib/components/FilterPanel";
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

export default function PostsPage() {
  useStore();
  const page = usePage();
  const state = useMutableState(() => ({
    filter: "all" as CircleFilter,
    visibility: "all" as PostAudienceFilter,
    composing: false,
    text: "",
    audience: "met" as "met" | "public",
    image: "",
    mediaLayout: "landscape" as "landscape" | "portrait",
  }));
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

  function publish(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!state.text.trim()) return;
    demo.posts.unshift({
      id: crypto.randomUUID(),
      authorId: "me",
      text: state.text.trim(),
      time: "Just now",
      audience: state.audience,
      liked: false,
      likes: 0,
      comments: [],
      ...(state.image
        ? {
            image: state.image === "video" ? "/images/art.jpg" : state.image,
            ...(state.image === "video"
              ? {
                  video: "/media/studio-moment.mp4",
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
      <section
        aria-label={"Posts by city"}
        className={["sc-postspage", "page-content narrow"]
          .filter(Boolean)
          .join(" ")}
      >
        {!groups.length ? (
          <>
            <header
              className={["sc-postspage", "posts-heading"]
                .filter(Boolean)
                .join(" ")}
            >
              <h1 className={["sc-postspage"].filter(Boolean).join(" ")}>
                {"Posts nearby"}
              </h1>
            </header>
            <p className={["sc-postspage", "empty"].filter(Boolean).join(" ")}>
              {"No posts match your search and filters."}
            </p>
          </>
        ) : null}
        {groups.map((group, index) => (
          <Fragment key={group.id}>
            <section
              data-circle={group.id}
              data-tier={group.tier}
              aria-labelledby={`post-circle-${index}`}
              className={["sc-postspage", "post-circle"]
                .filter(Boolean)
                .join(" ")}
            >
              <header
                className={["sc-postspage", "posts-heading"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {index === 0 ? (
                  <>
                    <h1
                      id={`post-circle-${index}`}
                      className={["sc-postspage"].filter(Boolean).join(" ")}
                    >
                      {group.title}
                    </h1>
                    {group.distanceKm !== undefined ? (
                      <>
                        <p
                          className={["sc-postspage", "distance"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {group.distanceKm === 0
                            ? "Your city"
                            : `About ${group.distanceKm} km away`}
                        </p>
                      </>
                    ) : null}
                  </>
                ) : (
                  <>
                    <h2
                      id={`post-circle-${index}`}
                      className={["sc-postspage"].filter(Boolean).join(" ")}
                    >
                      {group.title}
                    </h2>
                    {group.distanceKm !== undefined ? (
                      <>
                        <p
                          className={["sc-postspage", "distance"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {group.distanceKm === 0
                            ? "Your city"
                            : `About ${group.distanceKm} km away`}
                        </p>
                      </>
                    ) : null}
                  </>
                )}
              </header>
              <div
                className={["sc-postspage", "stack post-feed"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {group.posts.map((post, __index) => (
                  <Fragment key={post.id}>
                    <div
                      data-post-id={post.id}
                      data-author-id={post.authorId}
                      className={["sc-postspage", "post-entry"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      <PostCard
                        post={post}
                        onAuthor={(id) => openPanel({ kind: "profile", id })}
                      ></PostCard>
                    </div>
                  </Fragment>
                ))}
              </div>
            </section>
          </Fragment>
        ))}
      </section>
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
                    state.audience = event.currentTarget.value as
                      "met" | "public";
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
                </select>
              </label>
              <label className={["sc-postspage"].filter(Boolean).join(" ")}>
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
                    value={"/images/craft.jpg"}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"Crafting together"}
                  </option>
                  <option
                    value={"/images/garden.jpg"}
                    className={["sc-postspage"].filter(Boolean).join(" ")}
                  >
                    {"In the garden"}
                  </option>
                  <option
                    value={"/images/art.jpg"}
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
              </label>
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
                    src={state.image}
                    alt={"Selected example"}
                    className={["sc-postspage", "selected-photo"]
                      .filter(Boolean)
                      .join(" ")}
                  />
                </>
              ) : (
                <>
                  {state.image === "video" ? (
                    <>
                      <video
                        src={"/media/studio-moment.mp4"}
                        controls
                        muted
                        playsInline
                        aria-label={"Selected studio video"}
                        className={["sc-postspage", "selected-photo"]
                          .filter(Boolean)
                          .join(" ")}
                      ></video>
                    </>
                  ) : null}
                </>
              )}
              <button
                disabled={!state.text.trim()}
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
