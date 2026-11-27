import { useEffect, useId, useRef, useState, type ChangeEvent, type FormEvent } from "react";
import { backend } from "#lib/backend";
import { REAL_BACKEND } from "#lib/backend/mode";
import { useGuestAccount } from "#lib/backend/guest";
import type { PublishAudience } from "#lib/backend/types";
import { addLocalPost, demo, markPostPublished, notify } from "#lib/demo";
import { MAX_POST_IMAGES, POST_MEDIA_ACCEPT, mediaDuration, preparePostMedia, type PreparedPostMedia } from "#lib/demo-post-media";
import { currentPosition } from "#lib/places";
import { locationChoices, postLocation, type LocationChoice } from "#lib/post-location";
import type { GeoPoint, Post } from "#lib/types";
import { useMutableState } from "../pages/page-state";
import Icon from "./Icon";
import { LegalDialog } from "#lib/legal/LegalDocument";
import "./PostComposer.css";

interface Props {
  onPublished?: (hasAttachments: boolean) => void;
}

export function focusPostComposer(root: ParentNode | null = document) {
  const field = root?.querySelector<HTMLTextAreaElement>("[data-post-composer] textarea");
  field?.focus({ preventScroll: true });
  field?.scrollIntoView({ block: "center", behavior: "instant" });
}

function AttachmentPreview({ media, onRemove, disabled }: { media: PreparedPostMedia; onRemove: () => void; disabled: boolean }) {
  const image = useRef<HTMLImageElement>(null);
  useEffect(() => {
    const url = URL.createObjectURL(media.thumbnail);
    if (image.current) image.current.src = url;
    return () => URL.revokeObjectURL(url);
  }, [media]);
  return <li className="composer-media-preview">
    <img ref={image} alt={media.kind === "video" ? "Video preview" : "Photo preview"} />
    {media.duration !== undefined && <span>{mediaDuration(media.duration)}</span>}
    <button type="button" aria-label={`Remove ${media.kind === "video" ? "video" : "photo"}`}
      disabled={disabled} onClick={onRemove}>×</button>
  </li>;
}

const audiences = [
  ["met", "Met"], ["close", "Close friends"], ...(REAL_BACKEND ? [["public", "Everyone"]] as const : []),
] as const;

function CameraPreview({ onPhoto, onClose }: { onPhoto: (photo: File) => void; onClose: () => void }) {
  const video = useRef<HTMLVideoElement>(null);
  const [ready, setReady] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => {
    let active = true;
    let stream: MediaStream | undefined;
    void navigator.mediaDevices.getUserMedia({ video: { facingMode: "environment" } }).then((feed) => {
      const preview = video.current;
      if (!active || !preview) {
        feed.getTracks().forEach((track) => track.stop());
        return;
      }
      stream = feed;
      preview.srcObject = feed;
    }, () => { if (active) setError("The camera couldn’t be opened. You can choose a photo instead."); });
    return () => {
      active = false;
      stream?.getTracks().forEach((track) => track.stop());
    };
  }, []);
  function capture() {
    if (!video.current) return;
    const preview = video.current;
    const canvas = Object.assign(document.createElement("canvas"), { width: preview.videoWidth, height: preview.videoHeight });
    canvas.getContext("2d")?.drawImage(preview, 0, 0);
    canvas.toBlob((blob) => {
      if (blob) onPhoto(new File([blob], "Camera.jpg", { type: "image/jpeg" }));
    }, "image/jpeg", 0.92);
  }
  return <div className="composer-camera-preview" role="group" aria-label="Camera">
    {!error && <video ref={video} autoPlay playsInline muted onLoadedData={() => setReady(true)} />}
    {error && <p className="composer-status" role="alert">{error}</p>}
    <div className="composer-picker">
      {!error && <button type="button" disabled={!ready} onClick={capture}>Capture photo</button>}
      <button type="button" onClick={onClose}>Close camera</button>
    </div>
  </div>;
}

export default function PostComposer({ onPublished }: Props) {
  const id = useId();
  const input = useRef<HTMLInputElement>(null);
  const camera = useRef<HTMLInputElement>(null);
  const mounted = useRef(false);
  const locationRequest = useRef(0);
  const dragDepth = useRef(0);
  const [hasCamera, setHasCamera] = useState(false);
  const [guidelines, setGuidelines] = useState(false);
  const guestAccount = useGuestAccount();
  const state = useMutableState(() => ({
    text: "",
    textEngaged: false,
    audience: "met" as PublishAudience,
    publishing: false,
    media: [] as PreparedPostMedia[],
    picker: "" as "" | "location" | "audience" | "camera",
    progress: "",
    error: "",
    dragging: false,
    locationChoice: "none" as LocationChoice,
    exactSpot: null as GeoPoint | null,
    locating: "",
  }));
  useEffect(() => {
    mounted.current = true;
    const devices = navigator.mediaDevices;
    const updateCameras = () => {
      void devices?.enumerateDevices().then((list) => {
        if (mounted.current) setHasCamera(list.some((item) => item.kind === "videoinput"));
      }).catch(() => {});
    };
    updateCameras();
    devices?.addEventListener("devicechange", updateCameras);
    return () => {
      mounted.current = false;
      devices?.removeEventListener("devicechange", updateCameras);
    };
  }, []);
  const choices = locationChoices(demo.me);
  const location = postLocation(state.locationChoice, demo.me, state.exactSpot);
  const working = state.publishing || !!state.progress;
  const audienceLabel = audiences.find(([value]) => value === state.audience)?.[1] ?? "Met";
  const locationOptions = [
    ["city", choices.city ? `City · ${choices.city.label}` : "City", !choices.city],
    ["country", choices.country ? `Country · ${choices.country.label}` : "Country", !choices.country],
    ["exact", "Use my current location", false],
  ] as const;

  async function chooseLocation(choice: LocationChoice) {
    const request = ++locationRequest.current;
    state.picker = "";
    state.locationChoice = choice;
    state.locating = "";
    if (choice !== "exact") {
      state.exactSpot = null;
      return;
    }
    state.locating = "Finding your location…";
    try {
      const fix = await currentPosition({ enableHighAccuracy: true, timeout: 10000, maximumAge: 60000 });
      if (request !== locationRequest.current) return;
      state.exactSpot = { latitude: fix.coords.latitude, longitude: fix.coords.longitude };
      state.locating = "";
    } catch {
      if (request !== locationRequest.current) return;
      state.locating = "";
      state.locationChoice = "none";
      state.error = "Your location is unavailable. You can choose a city or country instead.";
    }
  }

  async function attach(files: File[]) {
    if (!files.length || state.progress || state.publishing) return;
    state.error = "";
    const result = [...state.media];
    const errors = new Set<string>();
    for (const [index, file] of files.entries()) {
      state.progress = `Preparing ${index + 1} of ${files.length}…`;
      try {
        const isVideo = file.type.startsWith("video/") || /\.(mp4|webm|mov)$/i.test(file.name);
        if (result.some(({ kind }) => kind === "video") || (isVideo && result.length))
          throw new Error("Choose up to eight photos or one video per post.");
        if (result.length >= MAX_POST_IMAGES) throw new Error("Choose up to eight photos per post.");
        const prepared = await preparePostMedia(file);
        if (!mounted.current) return;
        result.push(prepared);
        state.media = [...result];
      } catch (error) {
        if (!mounted.current) return;
        errors.add(error instanceof Error ? error.message : "Couldn’t prepare that file.");
      }
    }
    state.error = [...errors].join(" ");
    state.progress = "";
  }

  function chooseFiles(event: ChangeEvent<HTMLInputElement>) {
    const files = Array.from(event.currentTarget.files ?? []);
    event.currentTarget.value = "";
    void attach(files);
  }

  async function publish(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const text = state.text.trim();
    if ((!text && !state.media.length) || state.publishing || state.progress || state.locating) return;
    if (guestAccount) {
      // Posts are shared from an account; the draft stays here meanwhile.
      state.error = "Create an account to share posts. Your draft stays here.";
      guestAccount("signup");
      return;
    }
    state.publishing = true;
    state.error = "";
    try {
      let id: string | undefined;
      let shared = "Post shared.";
      if (REAL_BACKEND) {
        const result = await backend().posts.publish({ text, audience: state.audience, location: location ?? undefined, media: state.media });
        const outcome = typeof result === "object" ? result : { id: result, status: "published" as const, reason: undefined };
        id = outcome.id;
        if (outcome.status === "blocked") shared = `Your post wasn’t published. ${outcome.reason ?? "It may break the Community Guidelines."}`;
        else if (outcome.status && outcome.status !== "published") shared = "Your post is waiting for review. Only you can see it until then.";
      } else {
        const post: Post = {
          id: crypto.randomUUID(), authorId: demo.me.id, text, time: "Just now",
          createdAt: new Date().toISOString(), audience: state.audience, liked: false, likes: 0, comments: [],
          ...(location ? { location } : {}),
        };
        if (!await addLocalPost(post, state.media)) return;
        id = post.id;
      }
      if (id) markPostPublished(id);
      if (!mounted.current) return;
      const hadAttachments = state.media.length > 0;
      state.text = "";
      state.textEngaged = false;
      state.media = [];
      state.picker = "";
      state.locationChoice = "none";
      state.exactSpot = null;
      onPublished?.(hadAttachments);
      notify(shared);
    } catch (error) {
      state.error = (error as Error)?.name === "QuotaExceededError"
        ? "This device is out of demo storage. Remove an attachment or reset demo data and try again."
        : REAL_BACKEND ? "Couldn’t share this post." : "Couldn’t save this post on this device. Your draft is still here.";
    } finally {
      state.publishing = false;
    }
  }

  return (
    <form aria-label="Create a post" data-post-composer className="post-composer" onSubmit={publish}
      data-dragging={state.dragging || undefined} data-expanded={!!(state.textEngaged || state.text || state.media.length) || undefined}
      onBlur={(event) => {
        if (!event.currentTarget.contains(event.relatedTarget)) state.textEngaged = false;
      }}
      onDragEnter={(event) => {
        if (!event.dataTransfer.types.includes("Files")) return;
        event.preventDefault();
        dragDepth.current++;
        state.dragging = true;
      }}
      onDragOver={(event) => {
        if (event.dataTransfer.types.includes("Files")) event.preventDefault();
      }}
      onDragLeave={() => {
        dragDepth.current = Math.max(0, dragDepth.current - 1);
        if (!dragDepth.current) state.dragging = false;
      }}
      onDrop={(event) => {
        if (!event.dataTransfer.files.length) return;
        event.preventDefault();
        dragDepth.current = 0;
        state.dragging = false;
        void attach(Array.from(event.dataTransfer.files));
      }}
      onPaste={(event) => {
        if (!event.clipboardData.files.length) return;
        void attach(Array.from(event.clipboardData.files));
        if (!event.clipboardData.getData("text/plain")) event.preventDefault();
      }}
      onKeyDown={(event) => {
        if (event.key !== "Escape" || !state.picker) return;
        event.stopPropagation();
        const button = event.currentTarget.querySelector<HTMLButtonElement>("[aria-expanded=true]");
        state.picker = "";
        button?.focus();
      }}>
      <label htmlFor={id} className="sr-only">Your post</label>
      <textarea id={id} placeholder="What’s on your mind?" maxLength={5000} rows={1}
        onFocus={() => { state.textEngaged = true; }}
        readOnly={state.publishing} value={state.text} onChange={(event) => { state.text = event.currentTarget.value; }} />
      {state.media.length ? <ul className="composer-media-list" aria-label="Attachments">
        {state.media.map((media) => <AttachmentPreview key={media.id} media={media} disabled={working}
          onRemove={() => { state.media = state.media.filter((item) => item.id !== media.id); state.error = ""; }} />)}
      </ul> : null}
      <div className="composer-tools" role="group" aria-label="Post attachments and audience">
        {<>
          <input ref={input} hidden type="file" accept={POST_MEDIA_ACCEPT} multiple onChange={chooseFiles} />
          <input ref={camera} hidden type="file" accept="image/*" capture="environment" onChange={chooseFiles} />
          <button type="button" aria-label="Add photos or a video" title="Add photos or a video" disabled={working}
            aria-pressed={!!state.media.length} onClick={() => input.current?.click()}><Icon name="attachment" width={20} height={20} /></button>
          <button type="button" className="composer-camera" data-available={hasCamera || undefined}
            aria-label="Take a photo" title="Take a photo" disabled={working} aria-expanded={state.picker === "camera"}
            onClick={() => {
              if (matchMedia("(pointer: coarse)").matches) camera.current?.click();
              else state.picker = state.picker === "camera" ? "" : "camera";
            }}><Icon name="camera" width={20} height={20} /></button>
        </>}
        <button type="button" aria-label="Add location" title="Add location" aria-controls={state.picker === "location" ? id + "-picker" : undefined}
          aria-expanded={state.picker === "location"} data-active={!!location || undefined} disabled={state.publishing}
          onClick={() => { state.picker = state.picker === "location" ? "" : "location"; }}><Icon name="spaces" width={18} height={20} /></button>
        <button type="button" className="composer-audience" aria-label={`Audience: ${audienceLabel}`}
          aria-controls={state.picker === "audience" ? id + "-picker" : undefined}
          aria-expanded={state.picker === "audience"} data-active={state.audience === "close" || undefined} disabled={state.publishing}
          onClick={() => { state.picker = state.picker === "audience" ? "" : "audience"; }}>
          <Icon name={state.audience === "close" ? "heart" : "people"} width={18} height={18} /><span>{audienceLabel}</span>
        </button>
        <button type="submit" className="button primary composer-submit"
          disabled={(!state.text.trim() && !state.media.length) || working || !!state.locating}>{state.publishing ? "Posting…" : "Post"}</button>
      </div>
      {state.picker === "camera" && <CameraPreview onClose={() => { state.picker = ""; }} onPhoto={(photo) => {
        state.picker = "";
        void attach([photo]);
      }} />}
      {state.picker === "audience" && <div id={id + "-picker"} className="composer-picker" role="group" aria-label="Choose audience">
        {audiences.map(([value, label]) => <button type="button" key={value} aria-pressed={state.audience === value}
          onClick={() => { state.audience = value; state.picker = ""; }}>{label}</button>)}
      </div>}
      {state.picker === "location" && <div id={id + "-picker"} className="composer-picker" role="group" aria-label="Choose location">
        {locationOptions.map(([value, label, disabled]) => <button type="button" key={value} disabled={disabled}
          aria-pressed={state.locationChoice === value} onClick={() => void chooseLocation(value)}>{label}</button>)}
      </div>}
      {location && <button type="button" className="composer-location" aria-label={`Remove location ${location.label}`}
        disabled={state.publishing} onClick={() => void chooseLocation("none")}>{location.label} <span aria-hidden="true">×</span></button>}
      {state.audience === "public" && (state.textEngaged || !!state.text || !!state.media.length) && <p className="composer-status composer-public-note">
        Public posts are checked against the <a href="/legal/guidelines" onClick={(event) => { event.preventDefault(); setGuidelines(true); }}>Community Guidelines</a> before others can see them.
      </p>}
      {guidelines && <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} />}
      {(state.progress || state.locating) && <p className="composer-status" role="status">{state.progress || state.locating}</p>}
      {state.error && <p className="composer-status" role="alert">{state.error}</p>}
    </form>
  );
}
