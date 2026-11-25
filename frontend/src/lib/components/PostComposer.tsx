import { useId, useRef, type FormEvent } from "react";
import { backend } from "#lib/backend";
import { REAL_BACKEND } from "#lib/backend/mode";
import type { PublishAudience } from "#lib/backend/types";
import { demo, notify, saveDemo } from "#lib/demo";
import { demoPhoto, demoVideo, pictureSrc, videoOff, videoPlaceholder } from "#lib/media";
import { openOwnPost } from "#lib/own-post-route";
import { currentPosition } from "#lib/places";
import { locationChoices, postLocation, type LocationChoice } from "#lib/post-location";
import type { GeoPoint } from "#lib/types";
import { useMutableState } from "../pages/page-state";
import "./PostComposer.css";

export function focusPostComposer(root: ParentNode | null = document) {
  const field = root?.querySelector<HTMLTextAreaElement>("[data-post-composer] textarea");
  field?.focus({ preventScroll: true });
  field?.scrollIntoView({ block: "center", behavior: "instant" });
}

export default function PostComposer() {
  const id = useId();
  const options = useRef<HTMLDetailsElement>(null);
  const state = useMutableState(() => ({
    text: "",
    audience: "met" as PublishAudience,
    publishing: false,
    image: "",
    mediaLayout: "landscape" as "landscape" | "portrait",
    locationChoice: (REAL_BACKEND ? "none" : "city") as LocationChoice,
    exactSpot: null as GeoPoint | null,
    locating: "" as "" | "finding" | "denied" | "unavailable",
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
      if (state.locationChoice === "exact") state.locationChoice = choices.city ? "city" : "none";
    }
  }
  function publish(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!state.text.trim() || state.publishing || state.locating === "finding") return;
    if (REAL_BACKEND) {
      const location = postLocation(state.locationChoice, demo.me, state.exactSpot);
      state.publishing = true;
      void backend()
        .posts.publish({ text: state.text.trim(), audience: state.audience, location: location ?? undefined })
        .then((id) => {
          state.text = "";
          state.locationChoice = "none";
          state.exactSpot = null;
          if (options.current) options.current.open = false;
          if (id) void openOwnPost(id);
          notify("Post shared.");
        }, (error: Error) => notify(`Couldn’t share this post (${error.message}).`))
        .finally(() => { state.publishing = false; });
      return;
    }
    const id = crypto.randomUUID();
    const location = postLocation(state.locationChoice, demo.me, state.exactSpot);
    demo.posts.unshift({
      id,
      authorId: demo.me.id,
      text: state.text.trim(),
      time: "Just now",
      audience: state.audience === "public" ? "public" : "met",
      liked: false,
      likes: 0,
      comments: [],
      ...(location ? { location } : {}),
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
    if (options.current) options.current.open = false;
    state.text = "";
    state.image = "";
    state.locationChoice = "city";
    state.exactSpot = null;
    state.locating = "";
    void openOwnPost(id);
  }

  return (
    <form aria-label="Create a post" data-post-composer className="post-composer" onSubmit={publish}>
      <label htmlFor={id} className="sr-only">Your post</label>
      <textarea id={id} placeholder="What’s on your mind?" required maxLength={5000}
        value={state.text} onChange={(event) => { state.text = event.currentTarget.value; }} />
      <details ref={options}>
        <summary>Post options</summary>
        <div className="form-grid">
          <label>
            Share with
            <select value={state.audience} onChange={(event) => { state.audience = event.currentTarget.value as PublishAudience; }}>
              <option value="met">People I have met</option>
              <option value="public">Everyone</option>
              {REAL_BACKEND ? <option value="close">Close friends</option> : null}
            </select>
          </label>
          <fieldset className="sc-postspage post-location-choice">
            <legend>Location</legend>
            {([
              ["city", choices.city ? `City · ${choices.city.label}` : "City", !choices.city],
              ["country", choices.country ? `Country · ${choices.country.label}` : "Country", !choices.country],
              ["exact", "Specific location · I’m currently here", false],
              ["none", "None", false],
            ] as const).map(([value, label, disabled]) => (
              <label key={value}>
                <input type="radio" name={id + "-location"} value={value} disabled={disabled}
                  checked={state.locationChoice === value} onChange={() => void chooseLocation(value)} />
                <span>{label}</span>
              </label>
            ))}
            <small role="status">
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
          {!REAL_BACKEND ? (
            <label>
              Example media (optional)
              <select value={state.image} onChange={(event) => { state.image = event.currentTarget.value; }}>
                <option value="">Text only</option>
                <option value={demoPhoto("craft")}>Crafting together</option>
                <option value={demoPhoto("garden")}>In the garden</option>
                <option value={demoPhoto("art")}>Creative afternoon</option>
                <option value="video">Studio moment · video</option>
              </select>
            </label>
          ) : null}
          {state.image === "video" ? (
            videoOff(demoVideo("studio-moment")) ? (
              <img src={videoPlaceholder("compose/studio-moment", "portrait")} alt="Selected studio video" className="sc-postspage selected-photo" />
            ) : (
              <video src={demoVideo("studio-moment")} controls muted playsInline
                aria-label="Selected studio video" className="sc-postspage selected-photo" />
            )
          ) : state.image ? (
            <>
              <label>
                Photo layout
                <select value={state.mediaLayout} onChange={(event) => {
                  state.mediaLayout = event.currentTarget.value === "portrait" ? "portrait" : "landscape";
                }}>
                  <option value="landscape">Landscape</option>
                  <option value="portrait">Portrait</option>
                </select>
              </label>
              <img src={pictureSrc(`compose/${state.image.replace(/^.*\//, "").replace(/\.[a-z0-9]+$/i, "")}`, state.image, state.mediaLayout)}
                alt="Selected example" className="sc-postspage selected-photo" />
            </>
          ) : null}
        </div>
      </details>
      <button type="submit" className="button primary" disabled={!state.text.trim() || state.publishing || state.locating === "finding"}>
        Share post
      </button>
    </form>
  );
}
