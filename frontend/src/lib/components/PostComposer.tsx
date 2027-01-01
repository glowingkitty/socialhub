import { learnLockdown, lockdownKnown, lockdownState, refusedInLockdown } from "#lib/lockdown";
import { PUBLIC_AUDIO_CHANGED, loadPublicAudioChoice, localPublicAudioChoice, savePublicAudioChoice, type PublicAudioChoice } from "#lib/public-audio-choice";
import { needsUpgrade, upgradeFromError } from "#lib/upgrade";
import BottomSheet from "./BottomSheet";
import PostPollEditor, { blankQuestion } from "./PostPollEditor";
import { insertMention, mentionCandidates, mentionQuery, mentionsInText, projectMention, type MentionCandidate } from "#lib/chat-mentions";
import { gatheringLink, projectOptions } from "#lib/post-gatherings";
import { congressEvents } from "#lib/conference-schedule";
import type { MessageMention } from "#lib/types";
import MentionIcon from "./MentionIcon";
import { projectCover } from "./StoryView";
import MentionPicker from "./MentionPicker";
import { isDocumentFile } from "#lib/chat-files";
import { isPublicDocumentName, preparePostDocument, publicDocumentError } from "#lib/document-preview";
import { rasterAttachment } from "#lib/svg-attachments";
import ComposerActionRow, { ComposerActionIcon } from "./ComposerActionRow";
import { withDrawing } from "#lib/drawing";
import SketchEditor from "./SketchEditor";
import { EditorIconSvg } from "./PhotoEditorIcons";
import { flushSync } from "react-dom";
import { useEffect, useId, useLayoutEffect, useMemo, useReducer, useRef, useState, type ChangeEvent } from "react";
import AudienceIcon from "./AudienceIcon";
import Modal from "#lib/Modal";
import "./ReportDialog.css";
import { backend } from "#lib/backend";
import { askAt } from "#lib/notification-ask-flow";
import { mediaProvenance } from "#lib/backend/media-provenance";
import { REAL_BACKEND } from "#lib/backend/mode";
import { session } from "#lib/backend/real";
import { useGuestAccount } from "#lib/backend/guest";
import type { MediaAiCheck, MediaUploadState, ModerationStanding, PostModeration, PublishAudience, PublishProgress, PublishResult } from "#lib/backend/types";
import { AiLabel } from "./MediaBadges";
import { addLocalPost, demo, markPostPublished, notify } from "#lib/demo";
import { MAX_POST_IMAGES, POST_FILE_ACCEPT, POST_MEDIA_ACCEPT, POST_PHOTOS_ACCEPT, isPostVideo, mediaDuration, preparePostMedia, type PreparedPostMedia } from "#lib/demo-post-media";
import { cityAt, cityPoint, knownCity } from "#lib/places";
import { cityLocation, countryLocation, exactLocation, locationChoices, postLocation } from "#lib/post-location";
import { nameSpot } from "#lib/post-place-name";
import { gatheringPlaces } from "#lib/gathering-geo";
import PlacePicker from "./PlacePicker";
import { POST_DRAFT_DISCARDED, clearPostDraft, loadPostDraft, savePostDraft, type FlaggedMedia } from "#lib/post-draft-store";
import { localPostDrafts } from "#lib/post-drafts";
import type { DraftContent, PostDrafts as PostDraftsApi } from "#lib/backend/types";
import PostDrafts from "./PostDrafts";
import PostAudioPlayer from "./PostAudioPlayer";
import { tick } from "#lib/haptics";
import { draftCost, exceeded, limitMessage, quotaError, quotaNote, type PostQuota } from "#lib/post-quota";
import { POST_TEXT_COUNTER_FROM, POST_TEXT_LIMIT } from "#lib/post-media-limits";
import { photoGPS } from "#lib/photo-gps";
import type { GeoPoint, MeetingPlace, Post, PostLocation, PostPollDefinition } from "#lib/types";
import { useMutableState } from "../pages/page-state";
import Icon from "./Icon";
import { LegalDialog } from "#lib/legal/LegalDocument";
import ComposerMediaPreview from "./ComposerMediaPreview";
import { preparePhotoEdit, sameEdit, type DraftOriginal } from "#lib/composer-photo-edit";
import type { PhotoEdit } from "#lib/photo-edit";
import { testMediaUploads } from "#lib/backend/test-uploads";
import { looksLikePaidPromotion } from "#lib/demo-moderation";
import StatementOfReasons from "./StatementOfReasons";
import CrosspostPicker, { attachmentNotes } from "./CrosspostPicker";
import { bufferState, sendCrossposts, isDirect, serviceName, usable, type BufferView, type CrosspostBackend, type CrosspostMode, type CrosspostProblem } from "#lib/crosspost";
import { useStore } from "#lib/store";
import { t } from "#lib/i18n";
import { scheduledFor } from "#lib/post-schedule-copy";
import { formatNumber } from "#lib/i18n/format";
import { categoryLabel, longDate, type PlainKey } from "#lib/moderation-copy";
import "./PostComposer.css";
import { REFINED } from "#lib/refined";
import { friendlyError } from "#lib/backend/errors";
import { openPanel } from "#lib/panels";
import { pictureSrc } from "#lib/media";
import type { PlaceChoice } from "#lib/place-choices";
import type { NearbyPost } from "#lib/post-schedule";
import { MainButton } from "./ActionRow";
import PlaceChooser from "./PlaceChooser";
import { PostBoxAddSheet, PostBoxField, PostBoxKept, PostBoxLine, PostBoxNetworks, PostBoxTools, timeLine } from "./PostBox";
import PostBoxAudienceSheet from "./PostBoxAudienceSheet";
import PostScheduleSheet from "./PostScheduleSheet";
import { BarsArt } from "./SheetArt";

/** An attachment still being prepared on this device (a video being transcoded). */
interface PreparingTile { id: string; kind: "image" | "video"; progress: number }

/** Where pressing Post has got to. */
type PostingStage = { stage: "preparing" } | PublishProgress | { stage: "done" };

/** Static composer states for the bare component previews (no backend calls). */
export interface ComposerPreview {
  /** Drafts for the "…" menu's list (fixture). */
  drafts?: PostDraftsApi;
  text?: string;
  audience?: PublishAudience;
  /** Offer "Everyone" as in the real build. */
  publicAudience?: boolean;
  picker?: "audience";
  media?: PreparedPostMedia[];
  audio?: PreparedPostAudio;
  poll?: PostPollDefinition;
  preparing?: PreparingTile[];
  uploads?: Record<string, MediaUploadState>;
  /** Upload-time AI checks by media id (`MediaAiCheck`). */
  ai?: Record<string, MediaAiCheck>;
  posting?: PostingStage;
  blocked?: PostModeration;
  held?: boolean;
  restored?: boolean;
  standing?: ModerationStanding;
  /** Content hashes of items the check flagged earlier in this draft (never sent again). */
  flagged?: FlaggedMedia[];
  /** The text the check flagged (highlighted until it changes). */
  flaggedText?: string;
  /** What pressing Post answers in the preview (instead of the demo's local post). */
  publishResult?: PublishResult;
  /** The plan's posting quota as `post_quota` reports it. */
  quota?: PostQuota;
  /** "Is this a paid partnership or ad?" after Post (a public post that looks like promotion). */
  paidQuestion?: boolean;
  /** A chosen post location (the chip) and the place picked for it. */
  location?: PostLocation;
  place?: MeetingPlace;
  photoPosition?: GeoPoint;
  /** The time chosen in "Post later" (ISO). */
  scheduleAt?: string;
  /** Buffer connected (crosspost-preview.ts): "Also post to…" with its picker. */
  crosspost?: { api: CrosspostBackend; view: BufferView; picker?: boolean };
}

import PostAudioRecorder from "./PostAudioRecorder";
import type { PreparedPostAudio } from "#lib/post-audio";
import MessageSchedule from "./MessageSchedule";
import { demoPostSchedules, type MessageSchedules } from "#lib/scheduled-messages";
import { useScheduleHold } from "#lib/use-schedule-hold";

interface Props {
  onPublished?: (hasAttachments: boolean, scheduled: boolean) => void;
  preview?: ComposerPreview;
  shareReference?: string;
  /** Files shared into SocialHub, attached as soon as the composer opens. */
  sharedFiles?: File[];
  /** Refined design: after the × closed the box (the draft stays); the Posts overlay closes with it. */
  onClose?: () => void;
  /** Refined design: in the Posts overlay the box stays open on a press outside or while scrolling. */
  keepOpen?: boolean;
}

const audiencePreference = "post_composer_audience";

function rememberedAudience(value: unknown): PublishAudience {
  return value === "public" || value === "close" ? value : "met";
}

/** How many people an audience reaches, from close friends to everyone. */
const reach = (value: PublishAudience) => ["close", "met", "public"].indexOf(value);

function localAudience(key: string) {
  try { return rememberedAudience(localStorage.getItem(key)); } catch { return "met" as const; }
}

function cacheAudience(key: string, value: PublishAudience) {
  try { localStorage.setItem(key, value); } catch { /* Optional local fallback. */ }
}

function pendingCrosspostDefaults(key: string): string[] | undefined {
  try {
    const value: unknown = JSON.parse(localStorage.getItem(key) ?? "null");
    return Array.isArray(value) ? value.filter((id): id is string => typeof id === "string") : undefined;
  } catch { return undefined; }
}

function appendTranscript(text: string, transcript?: string) {
  const spoken = transcript?.trim();
  return spoken ? [text, spoken].filter(Boolean).join("\n\n") : text;
}

function DraftAudioPlayer({ audio }: { audio: PreparedPostAudio }) {
  const [url, setUrl] = useState("");
  useEffect(() => {
    const source = URL.createObjectURL(audio.file);
    setUrl(source);
    return () => URL.revokeObjectURL(source);
  }, [audio.file]);
  const clip = useMemo(() => ({
    duration: audio.duration, transcript: { text: "" }, source: async () => url,
  }), [url, audio.duration]);
  return url ? <PostAudioPlayer key={audio.id} draftFile={audio.file} clip={clip} /> : null;
}

export function focusPostComposer(root: ParentNode | null = document, { scroll = true }: { scroll?: boolean } = {}) {
  const field = root?.querySelector<HTMLTextAreaElement>("[data-post-composer] textarea");
  field?.focus({ preventScroll: true });
  if (scroll) field?.scrollIntoView({ block: "center", behavior: "instant" });
}

const formatDate = (iso: string | null | undefined) => longDate(iso);
const future = (iso: string | null | undefined) => !!iso && new Date(iso).getTime() > Date.now();

/** SHA-256 of a blob's bytes (hex): how a flagged item is recognised on this device. */
export async function contentHash(blob: Blob) {
  const digest = await crypto.subtle.digest("SHA-256", await blob.arrayBuffer());
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

/** The guideline a flagged item breaks, in plain words. */
const flagLabel = (category: string | undefined) => categoryLabel(category);

function TileProgress({ label, value }: { label: string; value: number }) {
  const percent = Math.round(Math.max(0, Math.min(1, value)) * 100);
  return <span className="composer-tile-progress">
    <span className="composer-tile-label">{t("composer.tileProgress", { label, percent })}</span>
    <span className="composer-bar" role="progressbar" aria-label={label} aria-valuemin={0} aria-valuemax={100} aria-valuenow={percent}>
      <span style={{ width: `${percent}%` }} />
    </span>
  </span>;
}

function AttachmentPreview({ media, upload, ai, onRemove, onOpen, applying, disabled, flagged, flagId }: { media: PreparedPostMedia; upload?: MediaUploadState; ai?: MediaAiCheck; onRemove: () => void; onOpen: () => void; applying?: boolean; disabled: boolean; flagged?: FlaggedMedia; flagId?: string }) {
  const image = useRef<HTMLImageElement>(null);
  useEffect(() => {
    const url = URL.createObjectURL(media.thumbnail);
    if (image.current) image.current.src = url;
    return () => URL.revokeObjectURL(url);
  }, [media]);
  const video = media.kind === "video";
  const sending = upload && upload.phase !== "uploaded" && upload.phase !== "failed";
  // Flagged by the check (or the same bytes as an item it flagged): marked, and Post waits until it is removed.
  if (flagged) return <li className="composer-media-preview" data-flagged={flagged.category || "flagged"}>
    <button type="button" className="composer-tile-open" aria-label={t(video ? "composer.a11yOpenVideoPreview" : "composer.a11yOpenPhotoPreview")} onClick={onOpen}>
      <img ref={image} alt={t(video ? "composer.altVideoPreview" : "composer.altPhotoPreview")} />
    </button>
    <button type="button" className="composer-tile-flag-remove" aria-describedby={flagId} disabled={disabled} onClick={onRemove}>
      {t(video ? "composer.removeFlaggedVideo" : "composer.removeFlaggedImage")}
    </button>
  </li>;
  return <li className="composer-media-preview" data-upload={upload?.phase} data-applying={applying || undefined}>
    {/* Opens the post viewer for a closer look (and the photo editor): ComposerMediaPreview. */}
    <button type="button" className="composer-tile-open" aria-label={t(video ? "composer.a11yOpenVideoPreview" : "composer.a11yOpenPhotoPreview")} onClick={onOpen}>
      <img ref={image} alt={t(video ? "composer.altVideoPreview" : "composer.altPhotoPreview")} />
    </button>
    {applying && <span className="composer-tile-progress composer-tile-applying" role="status">
      <span className="composer-tile-label">{t("composer.applyingEdits")}</span>
    </span>}
    {media.duration !== undefined && <span className="composer-tile-badge composer-tile-duration" data-upper={sending || upload?.phase === "failed" || applying || undefined}>{mediaDuration(media.duration)}</span>}
    {sending && <TileProgress label={t(upload.phase === "waiting" ? "composer.tileWaiting" : "composer.tileUploading")} value={upload.total ? upload.done / upload.total : 0} />}
    {upload?.phase === "uploaded" && <span className="composer-tile-done" role="img" aria-label={t(video ? "composer.a11yVideoUploaded" : "composer.a11yPhotoUploaded")}>✓</span>}
    {upload?.phase === "failed" && <span className="composer-tile-badge composer-tile-paused">{t("composer.uploadPaused")}</span>}
    {/* Upload-time AI check of a public draft (owner decision, 29 Nov 2026); a failure shows nothing. */}
    {ai?.phase === "checking" && <span className="composer-tile-ai-checking" data-ai-check="checking" role="img"
      aria-label={t("composer.a11yCheckingAi")} title={t("composer.a11yCheckingAi")} />}
    {ai?.phase === "done" && ai.ai && <span className="composer-tile-ai" data-ai-check="ai"
      title={t("composer.aiLooksGenerated")}>
      <AiLabel compact />
      <span className="sr-only">{t("composer.aiLooksGenerated")}</span>
    </span>}
    <button type="button" aria-label={t(video ? "composer.a11yRemoveVideo" : "composer.a11yRemovePhoto")} disabled={disabled} onClick={onRemove}>×</button>
  </li>;
}

function PreparingPreview({ tile, onRemove, disabled }: { tile: PreparingTile; onRemove: () => void; disabled: boolean }) {
  const video = tile.kind === "video";
  return <li className="composer-media-preview composer-media-preparing">
    <TileProgress label={t(video ? "composer.preparingVideo" : "composer.preparingPhoto")} value={tile.progress} />
    <button type="button" aria-label={t(video ? "composer.a11yStopPreparingVideo" : "composer.a11yStopPreparingPhoto")} disabled={disabled} onClick={onRemove}>×</button>
  </li>;
}

const ALL_AUDIENCES = [["met", "composer.audiencePeopleMet"], ["close", "composer.audienceCloseFriends"], ["public", "composer.audienceEveryone"]] as const satisfies readonly (readonly [PublishAudience, PlainKey])[];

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
    }, () => { if (active) setError(t("composer.cameraError")); });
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
  return <div className="composer-camera-preview" role="group" aria-label={t("composer.a11yCamera")}>
    {!error && <video ref={video} autoPlay playsInline muted onLoadedData={() => setReady(true)} />}
    {error && <p className="composer-status" role="alert">{error}</p>}
    <div className="composer-picker">
      {!error && <button type="button" disabled={!ready} onClick={capture}>{t("composer.capturePhoto")}</button>}
      <button type="button" onClick={onClose}>{t("composer.closeCamera")}</button>
    </div>
  </div>;
}

/** The single bar shown while posting: processing → upload → check → done. */
function postingBar(posting: PostingStage, preparing: PreparingTile[], media: PreparedPostMedia[], scheduling = false) {
  const noun = media.some(({ kind }) => kind === "video") ? "video" : media.length > 1 ? "photos" : "photo";
  switch (posting.stage) {
    case "preparing": {
      const share = preparing.length ? preparing.reduce((sum, tile) => sum + tile.progress, 0) / preparing.length : 1;
      const percent = Math.round(share * 100);
      return { value: Math.round(share * 10), label: preparing.some((tile) => tile.kind === "video") ? t("composer.barPreparingVideo", { percent }) : t("composer.barPreparingMedia", { percent }) };
    }
    case "uploading": {
      const share = posting.total ? posting.done / posting.total : 0;
      const percent = Math.round(share * 100);
      const label = posting.files > 1
        ? t(noun === "video" ? "composer.barUploadingVideoOf" : "composer.barUploadingPhotoOf", { file: posting.file, files: posting.files, percent })
        : t(noun === "video" ? "composer.barUploadingVideo" : noun === "photos" ? "composer.barUploadingPhotos" : "composer.barUploadingPhoto", { percent });
      return { value: 10 + Math.round(share * 75), label };
    }
    // A scheduled post says so instead of publishing or sharing (owner, build 14).
    case "checking": return { value: 90, label: t(scheduling ? "composer.barScheduling" : "composer.barPublishing") };
    case "sending": return { value: 90, label: t(scheduling ? "composer.barScheduling" : "composer.barSharing") };
    case "done": return { value: 100, label: t("composer.barPosted") };
  }
}

/** Fields that take focus (and the keyboard) themselves when pressed. */
const TEXT_ENTRY = "input:not([type=button],[type=checkbox],[type=radio],[type=range],[type=submit],[type=reset]),textarea,select,[contenteditable=true]";

/** First page load only: a draft found then is one the person didn't finish. */
let firstDraftLoad = true;

export default function PostComposer({ onPublished, preview, shareReference, sharedFiles, onClose, keepOpen = false }: Props) {
  const stay = useRef(keepOpen);
  stay.current = keepOpen;
  const fromShare = shareReference !== undefined;
  const id = useId();
  const files = useRef<HTMLInputElement>(null);
  const camera = useRef<HTMLInputElement>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  // A picker opened while writing (its button took the focus) gives it back when it closes (owner, build 14).
  const typingEndedAt = useRef(0);
  const refocusAfterPicker = useRef(false);
  const mounted = useRef(false);
  const locationRequest = useRef(0);
  const dragDepth = useRef(0);
  const form = useRef<HTMLFormElement>(null);
  const pressing = useRef(false);
  /** The composer was scrolled out of view while focused: collapse without moving the feed. */
  const scrolledAway = useRef(false);
  useEffect(() => {
    let pendingPress: number | null = null;
    let timer: ReturnType<typeof setTimeout>;
    const down = (event: PointerEvent) => {
      if (!event.isPrimary) return;
      pressing.current = true;
      const target = event.target instanceof Element ? event.target : null;
      const root = form.current;
      const inside = !!target && (!!root?.contains(target) || !!target.closest("dialog"));
      if (!root || inside || stay.current || !(state.textEngaged || state.picker || root.contains(document.activeElement))) return;
      // A press outside the composer leaves it. iOS Safari (and the Apple web views) keep a focused
      // field focused, with the keyboard up, when non-focusable content such as a post is tapped,
      // so no blur would ever come: blur it here. A press on another text field moves focus itself.
      const active = document.activeElement;
      pendingPress = event.pointerId;
      if (active instanceof HTMLElement && root.contains(active) && !target?.closest(TEXT_ENTRY)) active.blur();
    };
    const up = (event: PointerEvent) => {
      if (!event.isPrimary) return;
      pressing.current = false;
      if (event.pointerId !== pendingPress) return;
      pendingPress = null;
      // Let the click land before collapsing changes the position of cards below the composer.
      timer = setTimeout(() => {
        if (stay.current || form.current?.contains(document.activeElement)) return;
        state.textEngaged = false;
        state.picker = "";
      });
    };
    document.addEventListener("pointerdown", down, true);
    document.addEventListener("pointerup", up, true);
    document.addEventListener("pointercancel", up, true);
    return () => {
      clearTimeout(timer);
      document.removeEventListener("pointerdown", down, true);
      document.removeEventListener("pointerup", up, true);
      document.removeEventListener("pointercancel", up, true);
    };
  }, []);
  // Whether any part of the composer is on screen: the Posts floating buttons hide only while an
  // expanded composer is visible, so the + can still move a scrolled-away draft into the sheet.
  useEffect(() => {
    const root = form.current;
    if (!root || typeof IntersectionObserver === "undefined") return;
    const observer = new IntersectionObserver(([entry]) => root.toggleAttribute("data-on-screen", entry.isIntersecting));
    observer.observe(root);
    return () => observer.disconnect();
  }, []);
  // The text field can scroll away while the composer toolbar or attachments are still visible.
  useEffect(() => {
    const root = form.current;
    const input = field.current;
    if (!root || !input || typeof IntersectionObserver === "undefined") return;
    const observer = new IntersectionObserver((entries) => {
      // WebKit can scroll the opener out of view when it moves focus into the modal.
      // The top-layer audience picker owns its dismissal once opened.
      if (stay.current || (state.picker && state.picker !== "audio" && state.picker !== "camera")) return;
      const active = document.activeElement;
      const composerLeft = entries.some((entry) => entry.target === root && !entry.isIntersecting);
      const inputLeft = entries.some((entry) => entry.target === input && !entry.isIntersecting);
      if (!(composerLeft && (state.textEngaged || state.picker)) && !(inputLeft && active === input && !state.picker)) return;
      scrolledAway.current = true;
      if (active instanceof HTMLElement && root.contains(active)) active.blur();
      scrolledAway.current = false;
      if (state.textEngaged) collapseOutOfView(root);
      state.picker = "";
    });
    observer.observe(root);
    observer.observe(input);
    return () => observer.disconnect();
  }, []);
  const processing = useRef<Promise<void> | null>(null);
  const controllers = useRef(new Map<string, AbortController>());
  const draftReady = useRef(false);
  const [sketch, setSketch] = useState(false);
  const [pollDraft, setPollDraft] = useState<PostPollDefinition | null>(null);
  const [hasCamera, setHasCamera] = useState(false);
  const [guidelines, setGuidelines] = useState(false);
  /** The attachment open in the viewer (-1: none) and the ids whose photo edits are being applied. */
  const [viewing, setViewing] = useState(-1);
  const [applying, setApplying] = useState<string[]>([]);
  /** Each attachment's original file and saved edit, kept in memory until the post is sent. */
  const originals = useRef(new Map<string, DraftOriginal>());
  const edits = useRef(new Set<Promise<void>>());
  const [, rerender] = useReducer((n: number) => n + 1, 0);
  const guestAccount = useGuestAccount();
  const live = REAL_BACKEND && !preview;
  const account = live && session.phase === "signed_in" ? session.status?.account?.id : undefined;
  const audienceStorageKey = `socialhub.post-composer-audience.${account ?? "local"}`;
  const audienceWrite = useRef<Promise<void>>(Promise.resolve());
  const crossWrite = useRef<Promise<void>>(Promise.resolve());
  const crossDefaultsKey = `${audienceStorageKey}.crosspost`;
  const audienceChange = useRef(0);
  const uploads = live ? backend().posts.uploads : testMediaUploads();
  // Several drafts (docs/specs/posting.md "Drafts"): an account's are end-to-end encrypted and
  // synced through the core; the demo and guests keep theirs in this browser.
  const draftsApi: PostDraftsApi | undefined = preview ? preview.drafts
    : fromShare ? undefined
    : live && !guestAccount ? backend().posts.drafts ?? localPostDrafts : localPostDrafts;
  /** Saves of the open draft run one after another. */
  const saving = useRef<Promise<unknown>>(Promise.resolve());
  const state = useMutableState(() => ({
    text: preview?.text ?? shareReference ?? "",
    textEngaged: false,
    /** Refined: closed with ×. The draft shows on one line until the box is used again. */
    closed: false,
    draftLoaded: false,
    audience: preview ? (preview.audience ?? "met") : localAudience(audienceStorageKey),
    defaultAudience: localAudience(audienceStorageKey),
    usesDefaultAudience: !preview,
    publishing: !!preview?.posting,
    scheduling: false,
    posting: (preview?.posting ?? null) as PostingStage | null,
    media: preview?.media ?? [] as PreparedPostMedia[],
    audio: preview?.audio,
    poll: preview?.poll,
    audioTranscriptionFailed: false,
    /** The one-time public audio notice is open; posting resumes with the choice (and schedule). */
    audioNotice: null as null | { scheduleAt: string | null },
    /** The account's remembered public audio decision (public-audio-choice.ts). */
    audioChoice: (preview ? null : localPublicAudioChoice(account)) as PublicAudioChoice | null,
    preparing: preview?.preparing ?? [] as PreparingTile[],
    picker: (preview?.crosspost?.picker ? "audience" : preview?.picker ?? "") as "" | "location" | "audience" | "camera" | "audio" | "project" | "poll" | "scheduled" | "add" | "event",
    error: "",
    dragging: false,
    /** The place picked in the shared place picker (a venue, a spot on the map, or a search result). */
    place: (preview?.place ?? null) as MeetingPlace | null,
    /**
     * What the post will carry: the picked place exactly (named on this device, post-place-name.ts),
     * only its city, or only the country. Nothing else about the lookups is kept or sent.
     */
    location: (preview?.location ?? null) as PostLocation | null,
    locating: "",
    blocked: (preview?.blocked ?? null) as PostModeration | null,
    held: !!preview?.held,
    restored: !!preview?.restored,
    standing: (preview?.standing ?? null) as ModerationStanding | null,
    /** Items the check flagged in this draft, by content hash: never sent again. */
    flagged: preview?.flagged ?? [] as FlaggedMedia[],
    /** The flagged text and why (highlighted until it changes). */
    flaggedText: (preview?.flaggedText !== undefined ? { text: preview.flaggedText, category: preview.blocked?.category ?? "", reason: preview.blocked?.reason ?? "" } : null) as { text: string; category: string; reason: string } | null,
    /** A public post that looks like paid promotion waits for the author's yes or no (a nudge). */
    paidQuestion: (preview?.paidQuestion ? { id: "" } : null) as { id: string; scheduleAt?: string; targets?: string[] } | null,
    answeringPaid: false,
    /** The rejected post's id (its statement of reasons can be appealed). */
    blockedId: "",
    quota: (preview?.quota ?? null) as PostQuota | null,
    /** Buffer channels for this public post (null: the account's defaults) and the mode. */
    cross: null as string[] | null,
    crossProblems: {} as Record<string, CrosspostProblem[]>,
    /** The stored draft this is (none until it is first saved) and the revision it was saved at. */
    draftId: undefined as string | undefined,
    draftRevision: 0,
    draftsOpen: false,
    /** Refined design: the time chosen in "Post later"; Post then reads "Schedule". */
    scheduleAt: (preview?.scheduleAt ?? null) as string | null,
    /** The picture of the event or space chosen as the place, on the place button. */
    placeImage: "",
  }));
  useStore();
  useEffect(() => {
    if (preview) return;
    let active = true;
    const change = audienceChange.current;
    const apply = (value: PublishAudience) => {
      // Never public in lockdown (docs/specs/lockdown.md LD-21); the remembered choice stays.
      if (value === "public" && lockdownState.on) value = "met";
      state.defaultAudience = value;
      if (!state.usesDefaultAudience) return;
      // The choice of another device can arrive while a post is being written here for the people
      // it showed until then: only the person writing makes that circle wider, never this.
      const writing = !!(state.text || state.media.length || state.preparing.length || state.audio || state.poll);
      if (!writing || reach(value) < reach(state.audience)) state.audience = value;
    };
    apply(localAudience(audienceStorageKey));
    if (account) {
      void backend().preferences?.get().then((settings) => {
        const value = settings?.[audiencePreference];
        if (!active || change !== audienceChange.current || value === undefined) return;
        const audience = rememberedAudience(value);
        cacheAudience(audienceStorageKey, audience);
        apply(audience);
      }).catch(() => {});
    }
    return () => { active = false; };
  }, [account, audienceStorageKey, preview, lockdownState.on]);

  useEffect(() => {
    if (preview) return;
    let active = true;
    state.audioChoice = localPublicAudioChoice(account);
    void loadPublicAudioChoice(account).then((choice) => { if (active) state.audioChoice = choice; });
    const changed = (event: Event) => {
      const { account: who, choice } = (event as CustomEvent<{ account: string | null; choice: PublicAudioChoice | null }>).detail;
      if (who === (account ?? null)) state.audioChoice = choice;
    };
    window.addEventListener(PUBLIC_AUDIO_CHANGED, changed);
    return () => { active = false; window.removeEventListener(PUBLIC_AUDIO_CHANGED, changed); };
  }, [account, preview]);

  function chooseAudience(value: PublishAudience) {
    if (value === "public" && refusedInLockdown("post", () => chooseAudience(value))) return;
    state.audience = value;
    if (preview) return;
    audienceChange.current += 1;
    state.defaultAudience = value;
    state.usesDefaultAudience = false;
    cacheAudience(audienceStorageKey, value);
    if (!account) return;
    const preferences = backend().preferences;
    audienceWrite.current = audienceWrite.current.then(async () => {
      if (session.status?.account?.id === account) await preferences?.set(audiencePreference, value);
    }).catch(() => {});
  }

  // "Also post to…" through Buffer (docs/specs/crossposting.md): accounts with Buffer connected.
  const crossApi = preview?.crosspost?.api ?? (live && !guestAccount ? backend().crosspost : undefined);
  const buffer = preview?.crosspost?.view ?? bufferState.view;
  const crossChannels = crossApi && buffer?.connected ? (buffer.channels ?? []).filter(usable) : [];
  const crossOn = !state.poll && crossChannels.length > 0;
  const cachedDefaults = account ? pendingCrosspostDefaults(crossDefaultsKey) : undefined;
  const crossSelected = (state.poll ? [] : state.cross ?? cachedDefaults ?? buffer?.defaults ?? [])
    .filter((channel) => crossChannels.some((c) => c.id === channel));
  const crossMode: CrosspostMode = buffer?.mode ?? "now";
  const crossPublic = state.audience === "public" && !state.poll;
  /** Chosen channels the platforms would accept (a blocking problem skips one). */
  const targetsOf = (problems: Record<string, CrosspostProblem[]>) => crossSelected.filter((id) =>
    !(problems[id] ?? []).some((p) => p.level === "block" && p.constraint !== "text") &&
    !(crossMode === "queue" && crossChannels.some((channel) => channel.id === id && isDirect(channel.service))));
  const textIssueOf = (problems: Record<string, CrosspostProblem[]>) => targetsOf(problems)
    .flatMap((id) => problems[id] ?? []).find((p) => p.level === "block" && p.constraint === "text");
  const bufferAudioNote = crossPublic && crossSelected.length > 0 && !!state.audio;
  const crossTargets = targetsOf(state.crossProblems);
  const crossTextIssue = crossPublic ? textIssueOf(state.crossProblems) : undefined;
  const crossNotes = attachmentNotes(crossChannels, crossSelected, state.crossProblems, state.media.map((m) => m.kind));
  const crossMedia = (media: PreparedPostMedia[]) => media.map((item) => ({
    kind: item.kind, mime: item.file.type, size: item.file.size, duration: item.duration,
  }));
  const crossMediaKey = JSON.stringify(crossMedia(state.media));
  const photoPositions = useRef(new Map<string, GeoPoint>());
  const photoPosition = preview?.photoPosition ?? state.media.map((item) => photoPositions.current.get(item.id)).find(Boolean);
  // What each chosen platform would refuse, checked by the core as the draft changes.
  useEffect(() => {
    if (!crossApi || !crossPublic || !crossSelected.length) return;
    let active = true;
    const timer = setTimeout(() => {
      crossApi.check(crossSelected, state.text.trim(), crossMedia(state.media))
        .then((problems) => { if (active) state.crossProblems = problems; }, () => {});
    }, 300);
    return () => { active = false; clearTimeout(timer); };
  }, [crossApi, crossMode, crossPublic, crossSelected.join(","), state.text, crossMediaKey]);
  /** Remember the choice as the account's defaults (encrypted settings, every device). */
  function chooseCross(defaults: string[]) {
    state.cross = defaults;
    const cache = account && !preview;
    const pending = JSON.stringify(defaults);
    if (cache) {
      try { localStorage.setItem(crossDefaultsKey, pending); } catch { /* Optional local fallback. */ }
    }
    if (!crossApi) return;
    crossWrite.current = crossWrite.current.then(async () => {
      if (account && session.status?.account?.id !== account) return;
      const view = await crossApi.choose({ defaults });
      if (cache) {
        try {
          if (localStorage.getItem(crossDefaultsKey) === pending) localStorage.removeItem(crossDefaultsKey);
        } catch { /* Optional local fallback. */ }
      }
      if (!preview?.crosspost) bufferState.view = view;
    }).catch(() => {});
  }
  /** After publishing: send to Buffer in the background (or wait until the post is published). */
  function startCross(postId: string, targets: string[]) {
    if (!crossApi || !crossPublic || !postId || !targets.length) return;
    void sendCrossposts(crossApi, postId, targets, crossMode, (message) => notify(message));
  }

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
      // Leaving the page doesn't abandon the draft (it is stored), but stops unfinished preparing.
      for (const controller of controllers.current.values()) controller.abort();
    };
  }, []);

  // Background uploads report per-file progress.
  useEffect(() => uploads?.subscribe(rerender), [uploads]);
  // Start each public draft item's AI check as soon as its upload is complete (in the background;
  // typing and adding media go on); a Met or close-friends draft forgets the results.
  // Content hashes of each attachment (prepared bytes, and the chosen file when known), so an
  // item the check flagged is recognised when it is attached again (owner decision, 30 Nov 2026).
  const hashes = useRef(new Map<string, string[]>());
  const hashing = useRef(new Set<string>());
  const mediaKey = state.media.map(({ id }) => id).join("|");
  useEffect(() => {
    for (const item of state.media) {
      if (hashes.current.has(item.id) || hashing.current.has(item.id)) continue;
      hashing.current.add(item.id);
      void hashItem(item).then(() => {
        hashing.current.delete(item.id);
        if (mounted.current) rerender();
      });
    }
  }, [mediaKey]);
  const flagOf = (mediaId: string) => {
    const own = hashes.current.get(mediaId) ?? [];
    return state.flagged.find((entry) => entry.ids?.includes(mediaId) || entry.hashes.some((hash) => own.includes(hash)));
  };
  /** Known and not flagged: only such an item is uploaded or checked (a flagged one is never sent). */
  const sendable = (mediaId: string) => hashes.current.has(mediaId) && !flagOf(mediaId);
  const uploadKey = state.media.map(({ id }) => `${id}:${uploads?.state(id)?.phase ?? ""}:${sendable(id)}`).join("|");
  // No check while drafting (owner, 19 Dec 2026): a picture goes to the AI and moderation checks
  // only once Post is pressed with Everyone as the audience (post-uploads.ts `ready`), so a draft
  // that is switched to Met or close friends first has sent nothing. A result from an earlier
  // public attempt is forgotten when the audience changes.
  useEffect(() => {
    if (state.audience === "public") return;
    for (const { id } of state.media) uploads?.clearAi?.(id);
  }, [state.audience, uploadKey, uploads]);
  // Start uploads for attachments that have none yet (after a restore, or once signed in).
  useEffect(() => { for (const item of state.media) if (sendable(item.id)) uploads?.add(item); });

  async function loadStanding() {
    if (preview) return;
    const standing = await backend().posts.moderation?.().catch(() => null);
    if (mounted.current && standing !== undefined) state.standing = standing;
  }

  /** The plan's posting quota (the demo derives one from this browser's posts). */
  async function loadQuota() {
    if (preview) return state.quota;
    const quota = await backend().posts.quota?.().catch(() => null);
    if (mounted.current && quota !== undefined) state.quota = quota;
    return quota ?? null;
  }
  useEffect(() => { void loadQuota(); }, []);
  // Shared files are prepared and uploaded like files chosen in the composer.
  useEffect(() => { if (sharedFiles?.length) attach(sharedFiles); }, []);
  // The demo keeps its strikes in this browser (lib/demo-moderation.ts); accounts load them below.
  useEffect(() => { if (!live) void loadStanding(); }, []);

  // Restore an unfinished draft, then keep it stored while it changes.
  useEffect(() => {
    if (preview) return;
    if (live) void loadStanding();
    if (fromShare) return;
    let cancelled = false;
    const announce = firstDraftLoad;
    firstDraftLoad = false;
    void (async () => {
      // Synced drafts: the listing also lets the core reuse their stored media for this
      // browser's copy of the open draft instead of uploading it again.
      const synced = draftsApi?.synced ? await draftsApi.list().catch(() => null) : null;
      const draft = await loadPostDraft();
      if (cancelled) return;
      if (draft && !state.text && !state.media.length && !state.audio && !state.poll) {
        const stored = draft.draftId && synced?.find((entry) => entry.id === draft.draftId);
        if (synced && draft.draftId && !stored) {
          // Posted or deleted on another device meanwhile: that draft is done.
          void clearPostDraft();
        } else if (stored && stored.revision > (draft.revision ?? 0)) {
          // Changed on another device since: open the newer version.
          await openStored(draft.draftId!).catch(() => applyDraft(draft, draft.draftId, draft.revision));
          state.restored = announce;
        } else {
          applyDraft(draft, draft.draftId, draft.revision);
          state.restored = announce;
        }
      }
      draftReady.current = true;
      // Changes made while the stored draft was loading are saved now.
      if (!cancelled) state.draftLoaded = true;
    })();
    const discarded = () => reset();
    window.addEventListener(POST_DRAFT_DISCARDED, discarded);
    return () => {
      cancelled = true;
      window.removeEventListener(POST_DRAFT_DISCARDED, discarded);
    };
  }, []);
  // Autosize: the field is as tall as its text (at least one line, or the open height). A field
  // with text shows all of it, focused or not, and never scrolls (owner, build 14); only an empty,
  // unfocused field, or a box closed with ×, stays one line.
  const showPostText = !state.closed && (state.textEngaged || !!state.audio || !!state.text);
  useLayoutEffect(() => {
    const element = field.current;
    if (!element) return;
    element.style.height = "";
    const base = element.clientHeight;
    const needed = element.scrollHeight + (element.offsetHeight - element.clientHeight);
    // Collapsed (not being written): one line, never scrolling; open: grows with the text.
    if (showPostText && state.text && needed > base) element.style.height = `${needed}px`;
    // Collapsed with a draft: show its beginning, not wherever the caret was.
    if (!state.textEngaged) element.scrollTop = 0;
  }, [state.text, state.textEngaged, showPostText]);
  const openPicker = state.picker;
  const lastPicker = useRef(openPicker);
  useEffect(() => {
    const previous = lastPicker.current;
    lastPicker.current = openPicker;
    if (!previous && openPicker) {
      refocusAfterPicker.current = document.activeElement === field.current || Date.now() - typingEndedAt.current < 1000;
    } else if (previous && !openPicker && refocusAfterPicker.current) {
      refocusAfterPicker.current = false;
      // Closed by a press outside the composer: that leaves writing too, so no focus comes back.
      if (!state.textEngaged) return;
      const focusAtClose = document.activeElement;
      requestAnimationFrame(() => {
        // Not when another picker opened meanwhile: the focus belongs to it (as on Apple).
        if (state.publishing || state.picker) return;
        // Nor when the person already moved on to another control: its key press must reach it.
        const now = document.activeElement;
        if (now && now !== document.body && now !== focusAtClose) return;
        field.current?.focus({ preventScroll: true });
      });
    }
  }, [openPicker]);
  const draftKey = JSON.stringify([state.text, state.audience, state.location, state.place, state.media.map(({ id }) => id), state.flagged.length,
    state.audio?.id, state.poll]);
  useEffect(() => {
    if (preview || fromShare || !draftReady.current) return;
    const timer = setTimeout(() => {
      if (!state.text && !state.media.length && !state.audio && !state.poll) void clearPostDraft();
      else void savePostDraft({ ...draftContent(), draftId: state.draftId, revision: state.draftRevision });
    }, 250);
    return () => clearTimeout(timer);
  }, [draftKey, state.draftId, state.draftRevision, state.draftLoaded]);
  // The stored draft follows a little later (synced: once each attachment has finished uploading).
  const storedKey = draftKey + "|" + [...state.media, ...(state.audio ? [state.audio] : [])]
    .map(({ id }) => uploads?.handle?.(id) ?? "").join(",");
  useEffect(() => {
    if (preview || fromShare || !draftReady.current || !draftsApi) return;
    const timer = setTimeout(() => { void storeDraft(); }, 1200);
    return () => clearTimeout(timer);
  }, [storedKey, state.draftLoaded]);

  function draftContent(): DraftContent {
    return { text: state.text, audience: state.audience, location: state.location, place: state.place, media: state.media,
      flagged: state.flagged, audio: state.audio, poll: state.poll };
  }
  /** Show a stored draft (from this browser's copy or from the list). */
  function applyDraft(draft: DraftContent, draftId?: string, revision?: number) {
    state.text = appendTranscript(draft.text, draft.audio?.transcript?.text);
    state.audience = draft.audience;
    state.usesDefaultAudience = false;
    if (draft.location !== undefined) {
      state.location = draft.location;
      state.place = draft.place ?? null;
    } else {
      // A draft from before the place picker: its choice, and a spot named again on this device.
      const restored = postLocation(draft.locationChoice ?? "none", demo.me, draft.exactSpot) ?? null;
      state.location = restored;
      if (restored?.precision === "exact") {
        void nameSpot(restored).then((name) => { if (state.location === restored) state.location = { ...restored, label: name }; });
      }
    }
    state.media = draft.media;
    // Older drafts kept their transcript inside the attachment and could exclude the clip.
    state.audioTranscriptionFailed = false;
    state.audio = draft.audio && draft.includeAudio !== false
      ? { ...draft.audio, transcript: { text: "" } }
      : undefined;
    state.poll = draft.poll;
    state.flagged = draft.flagged ?? [];
    state.draftId = draftId;
    state.draftRevision = revision ?? 0;
  }
  async function openStored(id: string) {
    const opened = await draftsApi!.open(id);
    if (!mounted.current) return;
    applyDraft(opened.draft, opened.id, opened.revision);
  }
  /**
   * Save the open draft (one save at a time). An empty composer removes its draft. Another device's
   * change or deletion keeps this version as a new draft; media whose stored copies are gone are
   * left out and removed here too.
   */
  function storeDraft() {
    const run = saving.current.then(async () => {
      if (!draftsApi || state.publishing || !mounted.current) return;
      const content = draftContent();
      if (!content.text.trim() && !content.media.length && !content.audio && !content.poll) {
        const gone = state.draftId;
        state.draftId = undefined;
        state.draftRevision = 0;
        if (gone) await draftsApi.remove(gone).catch(() => {});
        return;
      }
      const startedWith = state.draftId;
      const result = await draftsApi.save(startedWith, state.draftRevision, content).catch(() => null);
      // Nothing changes when it failed (the next change tries again) or another draft was opened.
      if (!result || !mounted.current || state.draftId !== startedWith) return;
      state.draftId = result.id;
      state.draftRevision = result.revision;
      if (result.forked) notify(t("composer.draftForked"));
      if (result.dropped) {
        const gone = new Set(result.droppedIds ?? []);
        state.media = state.media.filter(({ id }) => !gone.has(id));
        if (state.audio && gone.has(state.audio.id)) state.audio = undefined;
        for (const id of gone) uploads?.forget?.(id);
        notify(t("composer.draftMediaDropped", { count: result.dropped }));
      }
    });
    saving.current = run.catch(() => {});
    return run;
  }
  /** Leave the open draft (it stays stored) and let its uploads belong to it. */
  async function leaveDraft() {
    await storeDraft();
    if (draftsApi?.synced) for (const item of [...state.media, ...(state.audio ? [state.audio] : [])]) uploads?.forget?.(item.id);
    reset();
    void clearPostDraft();
  }
  async function openDraft(id: string) {
    await leaveDraft();
    await openStored(id);
    state.restored = false;
    state.closed = false;
    state.textEngaged = true;
  }
  async function deleteDraft(id: string) {
    if (id === state.draftId) await discardDraft();
    else await draftsApi?.remove(id);
  }

  const choices = locationChoices(demo.me);
  const location = state.location ?? undefined;
  // The same picker as "Where you met": events and spaces right here come first.
  const gatherings = gatheringPlaces([...demo.events, ...demo.spaces]);
  const pickedSpot = !!state.place && typeof state.place.latitude === "number" && typeof state.place.longitude === "number";
  // "Just the city": the picked place's city, else your profile's city (no lookup for either).
  const cityName = state.place?.city ?? (pickedSpot ? undefined : choices.city?.label);
  const country = countryLocation(state.place?.country) ?? (state.place?.country ? undefined : countryLocation(choices.country?.label));
  const suspended = future(state.standing?.suspended_until) || !!state.standing?.suspended;
  const paused = !suspended && future(state.standing?.public_posts_until);
  // Public posts wait for one connection in person (docs/specs/posting.md).
  const needsMeeting = !suspended && !paused && !!state.quota?.needs_meeting;
  const publicBlocked = paused || needsMeeting;
  const working = state.publishing || !!state.preparing.length;
  const locked = state.publishing || suspended;
  const audiences = ALL_AUDIENCES.filter(([value]) => value !== "public" || REAL_BACKEND || preview?.publicAudience || state.poll);
  const audienceKey = audiences.find(([value]) => value === state.audience)?.[1];
  const audienceLabel = state.audience === "met" || !audienceKey ? t("composer.audienceMetShort") : t(audienceKey);
  const [project, setProject] = useState<MessageMention | null>(null);
  const [pickedMentions, setPickedMentions] = useState<MessageMention[]>([]);
  const [caret, setCaret] = useState<number | null>(null);
  const [activeMention, setActiveMention] = useState(0);
  const availableProjects = projectOptions();
  const linkedProject = project ? availableProjects.find(({ id }) => id === project.id) : undefined;
  const linkedCover = linkedProject && projectCover(linkedProject);
  const ownProjects = availableProjects.filter((item) => item.own || item.ownerId === demo.me.id || (!item.body && item.memberIds.includes(demo.me.id)));
  const mention = caret === null ? null : mentionQuery(state.text, caret, pickedMentions.map(({ name }) => name));
  const results = mention && mentionCandidates(mention.query, {
    spaces: demo.spaces, events: [...demo.events, ...congressEvents], projects: projectOptions(), meId: demo.me.id,
  });
  const mentionRows = results ? [...results.spaces, ...results.events, ...results.projects] : [];
  function pickMention(candidate: MentionCandidate) {
    if (!mention || caret === null) return;
    const picked = insertMention(state.text, mention.start, caret, candidate.mention.name);
    state.text = picked.text;
    setPickedMentions((items) => [...items, candidate.mention]);
    setCaret(null);
    requestAnimationFrame(() => field.current?.setSelectionRange(picked.caret, picked.caret));
  }
  function textWithReferences() {
    const references = mentionsInText(state.text, pickedMentions);
    if (project && !references.some(({ kind, id }) => kind === project.kind && id === project.id)) references.unshift(project);
    return [state.text.trim(), ...references.slice(0, 10).map(({ kind, id }) => gatheringLink(kind, id))].filter(Boolean).join("\n");
  }
  const audio = state.audio;
  const publicAudio = !!audio && state.audience === "public";
  const poll = state.poll && { questions: state.poll.questions.map(({ prompt, options }) => ({
    prompt: prompt.trim(), options: options.map((option) => option.trim()),
  })) };
  const pollBlocked = !!poll && (state.audience !== "public" || poll.questions.some(({ prompt, options }) =>
    !prompt || options.some((option) => !option) || new Set(options.map((option) => option.toLowerCase())).size !== options.length));
  const hasDraft = !!(state.text.trim() || audio || state.media.length || state.preparing.length || project || poll);
  const postMediaCost = audio && !(publicAudio && state.audioChoice === "transcript") ? [...state.media, audio] : state.media;
  const uploadState = (mediaId: string) => preview?.uploads?.[mediaId] ?? uploads?.state(mediaId);
  // AI check only while the draft is public: the server sees public media anyway. Met and
  // close-friends media never go to the check; switching to them drops the label.
  // A public draft: the check's result, or at once the item's own AI declaration (C2PA/IPTC), which
  // needs no check (docs/specs/posting.md "At Post, never while drafting").
  const aiState = (mediaId: string) => state.audience !== "public" ? undefined : preview?.ai?.[mediaId]
    ?? (state.media.some(({ id, aiProvenance }) => id === mediaId && aiProvenance) ? { phase: "done" as const, ai: true } : uploads?.ai?.(mediaId));
  const bar = state.posting ? postingBar(state.posting, state.preparing, state.media, state.scheduling) : null;
  // What this draft would use, and the first quota it would go over (checked before sending).
  const cost = state.quota ? draftCost(state.audience, postMediaCost, state.quota) : {};
  const overQuota = exceeded(state.quota, cost);
  // What the check flagged: attached items (by content hash) and the unchanged text. Post waits.
  const flaggedItems = state.media.map(({ id: mediaId }) => flagOf(mediaId)).filter((entry): entry is FlaggedMedia => !!entry);
  // What arrives after × (a picture, a recording, an answer about the post) shows the box again.
  const arrived = [state.media.length, state.preparing.length, audio ? 1 : 0, state.poll ? 1 : 0, project ? 1 : 0, state.blocked ? 1 : 0, state.paidQuestion ? 1 : 0, state.publishing ? 1 : 0, flaggedItems.length];
  const seen = useRef(arrived);
  useLayoutEffect(() => {
    if (state.closed && arrived.some((value, index) => value > seen.current[index])) state.closed = false;
    seen.current = arrived;
  });
  const flaggedMedia = flaggedItems[0];
  const flaggedCount = flaggedItems.length;
  const textFlagged = !!state.flaggedText && state.text.trim() === state.flaggedText.text;

  /**
   * Collapse while scrolled out of view, without moving what is on screen: at once (no height
   * transition), and where the browser has no scroll anchoring (Safari) the scroller moves by
   * the height the composer lost above the viewport.
   */
  function collapseOutOfView(root: HTMLFormElement) {
    const before = root.getBoundingClientRect();
    root.setAttribute("data-instant", "");
    flushSync(() => { state.textEngaged = false; });
    const lost = before.height - root.getBoundingClientRect().height;
    root.removeAttribute("data-instant");
    if (!lost || before.bottom > 0 || CSS.supports?.("overflow-anchor", "auto")) return;
    let scroller: Element | null = root.parentElement;
    while (scroller && !(scroller.scrollHeight > scroller.clientHeight && /auto|scroll/.test(getComputedStyle(scroller).overflowY))) scroller = scroller.parentElement;
    (scroller ?? document.scrollingElement)?.scrollBy(0, -lost);
  }

  function reset() {
    state.draftId = undefined;
    state.draftRevision = 0;
    if (!preview) {
      state.usesDefaultAudience = true;
      state.audience = state.defaultAudience;
    }
    setProject(null);
    setPickedMentions([]);
    setCaret(null);
    for (const controller of controllers.current.values()) controller.abort();
    controllers.current.clear();
    state.text = "";
    state.textEngaged = false;
    state.closed = false;
    state.media = [];
    state.audio = undefined;
    state.poll = undefined;
    state.audioTranscriptionFailed = false;
    originals.current.clear();
    photoPositions.current.clear();
    setViewing(-1);
    state.preparing = [];
    state.picker = "";
    locationRequest.current++;
    state.place = null;
    state.location = null;
    state.placeImage = "";
    state.scheduleAt = null;
    // Refined design: accounts are switched for one post only; the saved choice counts again.
    if (REFINED) state.cross = null;
    state.locating = "";
    state.blocked = null;
    state.blockedId = "";
    state.flagged = [];
    state.flaggedText = null;
    state.paidQuestion = null;
    state.restored = false;
    state.error = "";
  }

  /** After a post went out (or waits for review): clear the draft and say so. */
  function finished(shared: string, hadMedia: boolean, scheduled = false) {
    state.posting = { stage: "done" };
    const held = state.held;
    // Synced drafts are removed by posting; this browser's drafts here.
    if (state.draftId && !draftsApi?.synced) void draftsApi?.remove(state.draftId);
    reset();
    state.held = held;
    if (!preview && !fromShare) void clearPostDraft();
    onPublished?.(hadMedia, scheduled);
    if (shared) notify(shared);
    // The first post published asks for notifications in context (docs/specs/notification-permission.md).
    if (!preview && !scheduled) askAt("post");
    void loadStanding();
    void loadQuota();
  }

  /**
   * Mark what the check flagged: the text (highlighted until it changes) and each flagged item by
   * its content hash, so the same image is never sent again from this draft.
   */
  async function flagItems(moderation: PostModeration | undefined, text: string, media: PreparedPostMedia[]) {
    const flagged = moderation?.flagged;
    const category = moderation?.category ?? "";
    const reason = moderation?.reason ?? "";
    // An older server without per-item answers: the text when there is no media.
    const textFlag = flagged ? flagged.text : !media.length;
    state.flaggedText = textFlag && text ? { text, category, reason } : null;
    const added: FlaggedMedia[] = [];
    for (const index of flagged?.media ?? []) {
      const item = media[index];
      if (!item) continue;
      const source = item.document?.file ?? originals.current.get(item.id)?.source;
      const list = await Promise.all([contentHash(item.file), source && source !== item.file ? contentHash(source) : Promise.resolve("")]).catch(() => [] as string[]);
      added.push({ hashes: list.filter(Boolean), ids: [item.id], category, reason });
    }
    if (added.length && mounted.current) state.flagged = [...state.flagged, ...added];
  }

  /** The demo keeps the post in this browser. */
  async function addDemoPost(text: string, media: PreparedPostMedia[], paidPartnership?: boolean, scheduleAt?: string) {
    const post: Post = {
      id: crypto.randomUUID(), authorId: demo.me.id, text, time: "Just now", // i18n-ignore: demo fixture time
      poll, createdAt: new Date().toISOString(), audience: state.audience, liked: false, likes: 0, comments: [],
      ...(location ? { location } : {}),
      ...(paidPartnership ? { paidPartnership: true } : {}),
    };
    if (scheduleAt) {
      await demoPostSchedules().save({ id: post.id, text, due_at: scheduleAt, post, media, audio });
      return true;
    }
    if (!await addLocalPost(post, media, audio)) return false;
    markPostPublished(post.id);
    return true;
  }

  /** "Is this a paid partnership or ad?": yes adds the label, no posts it unlabelled. */
  async function answerPaid(paid: boolean) {
    const question = state.paidQuestion;
    if (!question || state.answeringPaid) return;
    state.answeringPaid = true;
    state.error = "";
    try {
      const hadMedia = state.media.length > 0;
      if (question.id) {
        const result = await backend().posts.setPaidPartnership!(question.id, paid);
        if (!mounted.current) return;
        if (question.scheduleAt) {
          if (result.status !== "scheduled") { state.error = t("schedule.postNotApproved"); return; }
          const targets = question.targets ?? [];
          const buffer = targets.filter((id) => !crossChannels.some((channel) => channel.id === id && isDirect(channel.service)));
          if (targets.length && (buffer.length !== targets.length || (buffer.length > 0 &&
              !await postBackend.scheduleBuffer?.(question.id, buffer).catch(() => false)))) {
            notify(t("schedule.bufferFailed"));
          }
          finished(question.scheduleAt ? scheduledFor(question.scheduleAt) : t("schedule.postScheduled"), hadMedia, true);
          return;
        }
        if (result.status && result.status !== "published") state.held = true;
        markPostPublished(question.id);
        // Published now: send the cross-posts that waited for the answer.
        if (!state.held && crossApi) void crossApi.resume().catch(() => {});
      } else if (!await addDemoPost(textWithReferences(), state.media, paid)) return;
      if (!mounted.current) return;
      finished(state.held ? "" : t(paid ? "composer.sharedPaid" : "composer.shared"), hadMedia);
    } catch {
      if (mounted.current) state.error = t("composer.answerError");
    } finally {
      if (mounted.current) state.answeringPaid = false;
    }
  }

  /** Abandon the draft: delete the stored draft, then cancel and delete its uploads. */
  async function discardDraft() {
    const id = state.draftId;
    const items = fromShare ? state.media.map(({ id }) => id) : null;
    reset();
    if (!preview && !fromShare) void clearPostDraft();
    field.current?.focus();
    // The stored draft goes first: the server keeps media a draft still references.
    await saving.current;
    if (id) await draftsApi?.remove(id).catch(() => {});
    if (items) items.forEach((item) => uploads?.discard(item));
    else uploads?.discardAll();
  }

  /**
   * A place from the shared picker: a venue or a search result is posted exactly with its name;
   * your own spot or a pin set on the map is named on this device first (one Photon lookup).
   */
  async function choosePlace(place: MeetingPlace | null) {
    const request = ++locationRequest.current;
    state.place = place;
    state.locating = "";
    state.error = "";
    if (!place) {
      state.location = null;
      return;
    }
    if (place.source !== "here") {
      // A typed name without a spot has no post location until a suggestion or the map gives one.
      state.location = exactLocation(place) ?? null;
      if (!place.city && state.location) void findCity(place);
      return;
    }
    state.locating = t("composer.namingPlace");
    const name = await nameSpot({ latitude: place.latitude!, longitude: place.longitude! });
    if (request !== locationRequest.current) return;
    state.locating = "";
    state.location = exactLocation(place, name) ?? null;
    // Its city and country, so the sheet can offer only those afterwards.
    if (REFINED && state.location) void findCity(place);
  }

  /**
   * A venue without a city (common for map places) gets one from a reverse lookup, as the
   * contact form does, so "Just the city" can name it. The post's label stays the venue's name.
   */
  async function findCity(place: MeetingPlace) {
    const found = await cityAt(place.latitude!, place.longitude!).catch(() => undefined);
    const [city, countryName] = found?.split(", ") ?? [];
    if (city && state.place === place) state.place = { ...place, city, country: place.country ?? countryName };
  }

  /** Only the city: the city's centre, never the picked spot. */
  async function chooseCity() {
    const request = ++locationRequest.current;
    state.error = "";
    const place = state.place;
    let label = cityName;
    if (!label && place && pickedSpot) {
      // The venue came without a city: one reverse lookup, as the contact form does.
      state.locating = t("composer.findingCity");
      const found = await cityAt(place.latitude!, place.longitude!).catch(() => undefined);
      if (request !== locationRequest.current) return;
      const [city, countryName] = found?.split(", ") ?? [];
      if (city) {
        label = city;
        state.place = { ...place, city, country: place.country ?? countryName };
      }
    }
    const centre = label ? (knownCity(label) ?? await cityPoint(label).catch(() => undefined)) : undefined;
    if (request !== locationRequest.current) return;
    state.locating = "";
    if (!label || !centre) {
      state.error = t("composer.cityNotFound");
      return;
    }
    state.location = cityLocation(label, centre);
    state.picker = "";
  }

  function chooseCountry(choice: PostLocation) {
    locationRequest.current++;
    state.locating = "";
    state.error = "";
    state.location = choice;
    state.picker = "";
  }

  function removeLocation() {
    locationRequest.current++;
    state.place = null;
    state.location = null;
    state.locating = "";
    state.picker = "";
  }

  const [more, setMore] = useState(false);

  function attach(files: File[], fromCamera = false) {
    if (!files.length || state.preparing.length || state.publishing || suspended) return;
    processing.current = prepare(files, fromCamera).finally(() => { processing.current = null; });
  }

  async function prepare(files: File[], fromCamera: boolean) {
    state.error = "";
    state.held = false;
    const errors = new Set<string>();
    for (const file of files) {
      const document = isDocumentFile(file.name, file.type);
      if (document && state.audience === "public" && !isPublicDocumentName(file.name)) {
        errors.add(publicDocumentError());
        continue;
      }
      const video = !document && isPostVideo(file);
      const count = state.media.length + state.preparing.length;
      if (state.media.some(({ kind }) => kind === "video") || state.preparing.some(({ kind }) => kind === "video") || (video && count)) {
        errors.add(t("composer.tooManyMixed"));
        continue;
      }
      if (count >= MAX_POST_IMAGES) {
        errors.add(t("composer.tooManyPhotos"));
        continue;
      }
      const tile: PreparingTile = { id: crypto.randomUUID(), kind: video ? "video" : "image", progress: 0 };
      const controller = new AbortController();
      controllers.current.set(tile.id, controller);
      state.preparing = [...state.preparing, tile];
      try {
        // The original still carries provenance before HEIC conversion, canvas export or transcoding.
        const provenance = document ? undefined : mediaProvenance(file, controller.signal);
        const source = video || document ? file : await rasterAttachment(file);
        const gps = !video && !document ? await photoGPS(source) : undefined;
        const prepared = document ? await preparePostDocument(file, tile.id) : await preparePostMedia(source, {
          id: tile.id,
          signal: controller.signal,
          keepWebm: !REAL_BACKEND,
          onProgress: (share) => {
            if (controller.signal.aborted) return;
            state.preparing = state.preparing.map((entry) => entry.id === tile.id ? { ...entry, progress: share } : entry);
          },
        });
        const declaration = await provenance;
        if (declaration) prepared.aiProvenance = declaration;
        if (!mounted.current || controller.signal.aborted) continue;
        if (!document) originals.current.set(prepared.id, { source, edit: null, kept: true });
        // Known content hashes first: an item the check flagged in this draft is never uploaded.
        await hashItem(prepared);
        if (!mounted.current || controller.signal.aborted) continue;
        if (gps) photoPositions.current.set(prepared.id, gps);
        state.media = [...state.media, { ...prepared, fromCamera }];
        // Upload in the background right away (real backend); the demo keeps media local.
        if (sendable(prepared.id)) uploads?.add(prepared);
      } catch (error) {
        if (!mounted.current) return;
        if (!controller.signal.aborted) errors.add(error instanceof Error ? error.message : t("composer.prepareError"));
      } finally {
        controllers.current.delete(tile.id);
        state.preparing = state.preparing.filter((entry) => entry.id !== tile.id);
      }
    }
    if (mounted.current) state.error = [...errors].join(" ");
  }

  /** Hash an attachment's prepared bytes and its chosen file (kept for this visit). */
  async function hashItem(item: PreparedPostMedia) {
    const source = originals.current.get(item.id)?.source;
    const list = await Promise.all([contentHash(item.file), source && source !== item.file ? contentHash(source) : Promise.resolve("")])
      .catch(() => [] as string[]);
    hashes.current.set(item.id, list.filter(Boolean));
  }

  function chooseFiles(event: ChangeEvent<HTMLInputElement>) {
    const files = Array.from(event.currentTarget.files ?? []);
    event.currentTarget.value = "";
    attach(files, event.currentTarget === camera.current);
  }

  function removeMedia(mediaId: string) {
    uploads?.discard(mediaId);
    hashes.current.delete(mediaId);
    originals.current.delete(mediaId);
    photoPositions.current.delete(mediaId);
    state.media = state.media.filter((item) => item.id !== mediaId);
    state.error = "";
  }

  /** The attachment an edit makes (or the original again), prepared and uploaded like a new one. */
  function editMedia(mediaId: string, edit: PhotoEdit | null) {
    const current = state.media.find((item) => item.id === mediaId);
    if (!current) return;
    const original = originals.current.get(mediaId) ?? { source: withDrawing(current.file, current.drawing?.strokes ?? []), edit: null, kept: false };
    if (sameEdit(edit, original.edit)) return;
    setApplying((ids) => [...ids, mediaId]);
    const apply = async () => {
      try {
        const prepared = await preparePhotoEdit(original, edit, current);
        if (!mounted.current || !state.media.some((item) => item.id === mediaId)) return;
        originals.current.delete(mediaId);
        originals.current.set(prepared.id, { ...original, edit });
        await hashItem(prepared);
        if (!mounted.current || !state.media.some((item) => item.id === mediaId)) return;
        const gps = photoPositions.current.get(mediaId);
        if (gps) photoPositions.current.set(prepared.id, gps);
        photoPositions.current.delete(mediaId);
        uploads?.discard(mediaId);
        state.media = state.media.map((item) => item.id === mediaId ? { ...prepared, fromCamera: item.fromCamera } : item);
        if (sendable(prepared.id)) uploads?.add(prepared);
      } catch (error) {
        if (mounted.current) state.error = error instanceof Error ? error.message : t("composer.editError");
      } finally {
        if (mounted.current) setApplying((ids) => ids.filter((id) => id !== mediaId));
      }
    };
    const run: Promise<void> = apply().finally(() => { edits.current.delete(run); });
    edits.current.add(run);
  }

  function failure(error: unknown) {
    const message = String((error as Error)?.message ?? error);
    if ((error as Error)?.name === "QuotaExceededError")
      return t("composer.errorStorage");
    if (!REAL_BACKEND) return t("composer.errorSaveLocal");
    if (REFINED && /scheduled_/.test(message)) return friendlyError(error, t("schedule.saveError"));
    if (/public_posting_paused/.test(message)) return t("composer.errorPublicPaused");
    if (/public_needs_meeting/.test(message)) return t("errors.publicNeedsMeeting");
    if (/account_suspended/.test(message)) return "";
    if (/post_rate_limited|429/.test(message)) return t("composer.errorRateLimited");
    if (/unsupported_public_document/.test(message)) return publicDocumentError();
    if (/document_too_large/.test(message)) return t("errors.documentTooLarge");
    if (/upload|media/.test(message)) return t("composer.errorUpload");
    return t("composer.errorShare");
  }

  const [scheduleNew, setScheduleNew] = useState(false);
  const [liveSchedules, setLiveSchedules] = useState<MessageSchedules>();
  const postBackend = backend().posts;
  const schedules = REAL_BACKEND ? liveSchedules : demoPostSchedules();
  const canSchedule = !preview && !pollBlocked && state.picker !== "audio" && hasDraft && !state.publishing && !state.paidQuestion && !guestAccount && !suspended;

  async function loadSchedules() {
    if (REAL_BACKEND && postBackend.schedules) setLiveSchedules(await postBackend.schedules());
  }

  useEffect(() => {
    if (scheduleNew || state.picker === "scheduled") void loadSchedules().catch(() => {});
  }, [scheduleNew, state.picker]);

  const holdToSchedule = useScheduleHold(canSchedule, () => {
    setScheduleNew(true);
    state.picker = "scheduled";
  });

  const displayedSchedules: MessageSchedules = {
    items: schedules?.items ?? [],
    async save(changes) {
      if (!schedules) throw new Error("scheduled_post_unavailable");
      await schedules.save(changes);
      await loadSchedules();
    },
    async cancel(id) {
      if (!schedules) throw new Error("scheduled_post_unavailable");
      await schedules.cancel(id);
      await loadSchedules();
    },
  };

  /** The answer to the public audio notice: remembered for the account, then posting resumes. */
  function decidePublicAudio(choice: PublicAudioChoice) {
    const pending = state.audioNotice;
    state.audioNotice = null;
    state.audioChoice = choice;
    void savePublicAudioChoice(preview ? null : account, preview ? null : choice).catch(() => {});
    void publish(pending?.scheduleAt ?? undefined, choice);
  }

  async function publish(scheduleAt?: string, audioDecision?: PublicAudioChoice) {
    // The first public post with a clip asks once: audio, or only its transcript (docs/specs/posting.md).
    const decision = publicAudio ? audioDecision ?? state.audioChoice : undefined;
    const sendAudio = decision === "transcript" ? undefined : audio;
    if (!hasDraft || pollBlocked || state.picker === "audio" || state.publishing || state.locating || suspended || state.paidQuestion || overText) return;
    if (overQuota || flaggedMedia || textFlagged) return;
    if (state.audience === "public" && !lockdownKnown() && !(await learnLockdown())) return;
    if (state.audience === "public" && refusedInLockdown("post")) return;
    if (state.audience === "public" && paused) {
      state.error = t("composer.errorPublicPausedUntil", { date: formatDate(state.standing?.public_posts_until) });
      return;
    }
    if (state.audience === "public" && needsMeeting) return;
    if (guestAccount) {
      // Posts are shared from an account; the draft stays here meanwhile.
      state.error = t("composer.errorGuest");
      guestAccount("signup");
      return;
    }
    // A Free account publishes nothing (any audience; replies stay free): the upgrade sheet
    // opens and the draft stays here (docs/specs/subscriptions.md).
    if (!preview && needsUpgrade("post")) return;
    if (publicAudio && !decision) {
      state.audioNotice = { scheduleAt: scheduleAt ?? null };
      return;
    }
    state.publishing = true;
    state.scheduling = !!scheduleAt;
    state.error = "";
    state.blocked = null;
    state.held = false;
    state.restored = false;
    state.picker = "";
    try {
      // A save of this draft that is under way finishes first, so posting removes the right one.
      await saving.current;
      // Attachments still being prepared finish first (shown on the same bar).
      while (processing.current || edits.current.size) {
        state.posting = { stage: "preparing" };
        await (processing.current ?? Promise.all(edits.current));
      }
      if (!mounted.current) return;
      const text = textWithReferences();
      const media = state.media;
      if (state.error || (!text && !media.length && !sendAudio && !poll)) return;
      if ([...text].length > POST_TEXT_LIMIT) { state.error = t("composer.linksRoom"); return; }
      if (state.audience === "public" && media.some((item) => item.document && !isPublicDocumentName(item.document.filename))) {
        state.error = publicDocumentError();
        return;
      }
      // Attachments finished preparing meanwhile: check them against the quota too.
      if (exceeded(state.quota, state.quota ? draftCost(state.audience, sendAudio ? [...media, sendAudio] : media, state.quota) : {})) return;
      let targets: string[] = [];
      if (crossApi && crossPublic && crossSelected.length) {
        const updated = await crossApi.check(crossSelected, text, crossMedia(media));
        if (!mounted.current) return;
        state.crossProblems = updated;
        if (textIssueOf(updated)) {
          if (!REFINED) state.picker = "audience";
          return;
        }
        targets = targetsOf(updated);
      }
      let shared = t("composer.shared");
      if (REAL_BACKEND || preview?.publishResult) {
        const result = preview?.publishResult
          ? await new Promise<PublishResult>((resolve) => setTimeout(() => resolve(preview.publishResult!), 150))
          : await backend().posts.publish({ text, audience: state.audience, location: location ?? undefined, media, audio: sendAudio, scheduleAt, poll, draftId: draftsApi?.synced ? state.draftId : undefined },
            (progress) => { if (mounted.current) state.posting = progress; });
        const outcome: PublishResult = typeof result === "object" ? result : { id: result ?? "", status: "published" };
        if (!mounted.current) return;
        if (outcome.status === "needs_paid_promotion_answer") {
          // Looks like paid promotion: one quick question, then it is published as checked.
          state.paidQuestion = { id: outcome.id, scheduleAt, targets };
          if (scheduleAt) {
            setScheduleNew(false);
            return true;
          }
          // Buffer waits for the answer (the cross-posts stay pending until it is published).
          startCross(outcome.id, targets);
          return;
        }
        if (outcome.status === "blocked") {
          // Never stored as a post: keep the text and media here with the reason.
          state.blocked = outcome.moderation ?? { reason: outcome.reason };
          state.blockedId = outcome.id;
          // Strikes are never shown here; the standing only tells whether posting is restricted now.
          if (outcome.moderation?.strikes) state.standing = outcome.moderation.strikes;
          await flagItems(outcome.moderation, text, media);
          return;
        }
        if (scheduleAt) {
          if (outcome.status !== "scheduled") return false;
          const buffer = targets.filter((id) => !crossChannels.some((channel) => channel.id === id && isDirect(channel.service)));
          if (targets.length && (buffer.length !== targets.length || (buffer.length > 0 &&
              !await postBackend.scheduleBuffer?.(outcome.id, buffer).catch(() => false)))) {
            notify(t("schedule.bufferFailed"));
          }
          await loadSchedules();
          shared = scheduledFor(scheduleAt);
        } else {
        if (outcome.status && outcome.status !== "published") {
          state.held = true;
          shared = "";
        }
        if (outcome.id) markPostPublished(outcome.id);
        if (outcome.id) startCross(outcome.id, targets);
        }
      } else if (scheduleAt) {
        if (!await addDemoPost(text, media, undefined, scheduleAt)) return;
        shared = scheduledFor(scheduleAt);
      } else {
        // The demo's stand-in for the check's paid-promotion hint (public drafts only).
        if (state.audience === "public" && looksLikePaidPromotion(text)) {
          state.paidQuestion = { id: "" };
          return;
        }
        if (!await addDemoPost(text, media)) return;
      }
      if (!mounted.current) return;
      finished(shared, media.length > 0 || !!sendAudio, !!scheduleAt);
      return true;
    } catch (error) {
      if (!mounted.current) return;
      if (/account_suspended|public_posting_paused/.test(String((error as Error)?.message))) void loadStanding();
      if (/public_needs_meeting/.test(String((error as Error)?.message))) void loadQuota();
      if (upgradeFromError(error, "post")) return;
      const quota = quotaError(error);
      if (quota) {
        // A plan limit: say which one and when it opens again, from the fresh numbers.
        const fresh = await loadQuota();
        if (mounted.current) state.error = limitMessage(quota, fresh, state.media.some(({ kind }) => kind === "video"));
        return;
      }
      state.error = failure(error);
    } finally {
      if (mounted.current) {
        state.publishing = false;
        state.scheduling = false;
        state.posting = null;
      }
    }
  }

  const blockedCategory = flagLabel(state.blocked?.category);
  const blockedHint = t(flaggedMedia && textFlagged ? "composer.blockedHintBoth"
    : flaggedMedia ? "composer.blockedHintMedia"
    : textFlagged ? "composer.blockedHintText"
    : "composer.blockedHint");
  // Strikes stay private (owner decision, 30 Nov 2026): only an active restriction shows here.
  const restriction = !suspended ? ""
    : state.standing?.freeze ? t("composer.restrictionReview")
    : state.standing?.review_pending
      ? future(state.standing?.suspended_until) ? t("composer.restrictionReviewNotBefore", { date: formatDate(state.standing?.suspended_until) }) : t("composer.restrictionReview")
      : t("composer.restrictionUntil", { date: formatDate(state.standing?.suspended_until) });
  const pausedNote = paused && !state.blocked && ((!REFINED && state.picker === "audience") || state.audience === "public");
  const engaged = state.textEngaged || hasDraft;
  // Open while being written, or while it shows attachments, a posting bar or a question. A
  // text-only draft collapses to the one-line field when the composer is left (the text stays).
  const expanded = !!(state.textEngaged || state.picker === "audio" || state.audio || state.poll || state.media.length || state.preparing.length || state.blocked || state.publishing || state.paidQuestion);
  // Only near the limit (2 or fewer left); the server enforces it in the background.
  const quotaText = engaged && !suspended && !state.blocked && !(publicBlocked && state.audience === "public")
    ? quotaNote(state.quota, state.audience) : "";
  // Text limit (owner decision, 29 Nov 2026): 2,200 characters like Instagram; the counter shows
  // from 2,000 and posting is blocked above the limit (the server refuses longer text too).
  const characters = [...state.text].length;
  const overText = characters > POST_TEXT_LIMIT;
  const openGuidelines = (event: { preventDefault(): void }) => { event.preventDefault(); setGuidelines(true); };

  /** The Posts overlay keeps the box open even while nothing is written. */
  const closed = REFINED && !keepOpen && state.closed && !state.textEngaged && hasDraft;
  const boxOpen = keepOpen || (expanded && !closed);
  /** Refined design (PostBox.tsx): × closes the box and leaves the draft as it is. */
  function closeBox() {
    if (document.activeElement instanceof HTMLElement && form.current?.contains(document.activeElement)) document.activeElement.blur();
    state.picker = "";
    state.textEngaged = false;
    // Without the cursor a written text stays whole; × is asked to make the box small.
    state.closed = true;
    onClose?.();
  }
  /** One tap in the place picker. An event or space without a public spot is linked instead. */
  function pickPlace(choice: PlaceChoice) {
    const item = choice.kind === "event" ? [...demo.events, ...congressEvents].find(({ id }) => id === choice.mention.id)
      : choice.kind === "space" ? demo.spaces.find(({ id }) => id === choice.mention.id) : undefined;
    state.placeImage = item?.image ? pictureSrc(`${choice.kind}/${item.id}`, item.image) ?? "" : "";
    if (choice.kind === "country") {
      const only = countryLocation(choice.place.name);
      if (only) chooseCountry(only);
      return;
    }
    if (choice.kind === "city") {
      // The country stays that of the picked place, not the profile's.
      if (state.place?.city !== choice.place.name) state.place = null;
      const { name, latitude, longitude } = choice.place;
      if (typeof latitude !== "number" || typeof longitude !== "number") { void chooseCity(); return; }
      locationRequest.current++;
      state.locating = "";
      state.error = "";
      state.location = cityLocation(name, { latitude, longitude });
      return;
    }
    if (choice.kind === "place") { void choosePlace(choice.place); return; }
    const spot = choice.place && exactLocation(choice.place);
    if (!spot) { setProject(choice.mention); return; }
    // A private event's name stays out of the post: only its venue shows.
    void choosePlace(choice.public ? { ...choice.place!, name: choice.mention.name } : choice.place!);
  }
  const addable = (picker: typeof state.picker) => () => { state.picker = picker; };
  const chooseFrom = (accept: string) => () => {
    if (!files.current) return;
    files.current.accept = accept;
    files.current.click();
  };
  const boxAudiences = audiences.map(([value, label]) => ({ value, label: value === "met" ? t("composer.audienceMetShort") : t(label), paused: value === "public" && publicBlocked }));
  const canPost = hasDraft && !pollBlocked && state.picker !== "audio" && !overText && !crossTextIssue && !state.publishing && !state.paidQuestion
    && !state.locating && !suspended && !flaggedMedia && !textFlagged && !(publicBlocked && state.audience === "public") && !overQuota;
  /** My own posts near a chosen time: the ones waiting, and today's from this device's list. */
  const nearbyPosts = (): NearbyPost[] => [
    ...displayedSchedules.items.filter(({ status }) => status !== "sent").map((item) => ({ id: item.id, at: item.due_at, text: item.body?.text ?? "" })),
    ...demo.posts.filter((post) => post.authorId === demo.me.id && post.createdAt && !displayedSchedules.items.some(({ id }) => id === post.id)
      && Date.now() - Date.parse(post.createdAt) < 86_400_000)
      .map((post) => ({ id: post.id, at: post.createdAt!, text: post.text, audience: post.audience })),
  ];
  const cityPlace = cityName ? { name: cityName, source: "typed" as const, ...(state.place?.city ? {} : choices.city?.point) } : undefined;
  const postBox = REFINED && <>
    {(location || state.scheduleAt) && <div className="post-box-lines">
      {location && <PostBoxLine kind="place" icon="map-pin" text={location.label} label={t("composer.a11yChangeLocation", { place: location.label })}
        removeLabel={t("composer.a11yRemoveLocation", { place: location.label })} disabled={locked} onOpen={addable("location")}
        onRemove={() => { state.placeImage = ""; removeLocation(); }} />}
      {state.scheduleAt && <PostBoxLine kind="time" icon="calendar-clock" text={timeLine(state.scheduleAt)}
        detail={crossPublic && crossTargets.length ? t("schedule.scheduledBuffer") : undefined} label={t("schedule.changeTime", { when: timeLine(state.scheduleAt) })}
        removeLabel={t("schedule.removeTime")} disabled={locked} onOpen={addable("scheduled")} onRemove={() => { state.scheduleAt = null; }} />}
    </div>}
    {pollBlocked && state.audience !== "public" && <p className="composer-status" role="status">{t("posts.pollPublic")}</p>}
    {crossOn && crossPublic && (boxOpen || hasDraft) && <PostBoxNetworks id={id + "-networks"} channels={crossChannels} selected={crossSelected}
      problems={state.crossProblems} mode={crossMode} disabled={locked}
      onToggle={(channel, on) => { state.cross = on ? [...crossSelected, channel].slice(0, 10) : crossSelected.filter((c) => c !== channel); }} />}
    <PostBoxTools open={boxOpen} audiences={boxAudiences} audience={state.audience} onAudience={chooseAudience} onAudienceSheet={addable("audience")}
      onAdd={addable("add")} onMic={() => { state.picker = state.picker === "audio" ? "" : "audio"; }} micActive={state.picker === "audio"} micDisabled={working}
      placeLabel={location?.label} placeImage={location && state.placeImage ? state.placeImage : undefined} onPlace={addable("location")} disabled={locked}
      compact={crossPublic && !boxOpen && !hasDraft ? crossChannels.filter((channel) => crossTargets.includes(channel.id)) : undefined}
      submit={canPost ? { ...holdToSchedule, label: t(state.scheduleAt ? "schedule.button" : "composer.post") } : null}>
      <input ref={files} hidden type="file" accept={POST_MEDIA_ACCEPT} multiple data-post-attachment onChange={chooseFiles} />
      <input ref={camera} hidden type="file" accept="image/*,video/*" capture="environment" onChange={chooseFiles} />
    </PostBoxTools>
    {state.picker === "add" && <PostBoxAddSheet onClose={() => { state.picker = ""; }} tiles={[
      { icon: "camera", label: t("composer.a11yCamera"), disabled: working || suspended, run: () => {
        if (matchMedia("(pointer: coarse)").matches) camera.current?.click();
        else state.picker = "camera";
      } },
      { icon: "image", label: t("composer.photo"), disabled: working, run: chooseFrom(POST_PHOTOS_ACCEPT) },
      { icon: "file-text", label: t("composer.file"), disabled: working, run: chooseFrom(POST_FILE_ACCEPT) },
      { icon: "folder-kanban", label: t("shell.kindProject"), run: () => {
        state.picker = "project";
        void backend().projects?.of("me").catch(() => undefined);
      } },
      { icon: "calendar", label: t("places.kindEvent"), run: addable("event") },
      { icon: "chart-column", label: t("posts.pollPoll"), disabled: working, run: () => {
        setPollDraft(state.poll ?? { questions: [blankQuestion()] });
        state.picker = "poll";
      } },
      { icon: "pen-tool", label: t("drawing.sketch"), disabled: working || state.media.length >= MAX_POST_IMAGES || state.media.some(({ kind }) => kind === "video"),
        run: () => setSketch(true) },
      { icon: "clock", label: t("shell.later"), run: addable("scheduled") },
    ]} more={draftsApi ? [{ icon: "pencil", label: t("composer.drafts"), run: () => { state.draftsOpen = true; } }] : []} />}
    {state.picker === "audience" && <PostBoxAudienceSheet audiences={boxAudiences} audience={state.audience} onAudience={chooseAudience} onClose={() => { state.picker = ""; }}
      note={paused ? t("composer.publicPausedDetails", { date: formatDate(state.standing?.public_posts_until) })
        : needsMeeting ? `${t("composer.needsMeeting")} ${t("composer.needsMeetingDetails")}` : undefined} />}
    <PlaceChooser open={state.picker === "location"} purpose="post" city={cityPlace} country={country?.label} photoPosition={photoPosition} onPick={pickPlace} onClose={() => { state.picker = ""; }} />
    <PlaceChooser open={state.picker === "event"} purpose="post" allow={["event"]} heading={t("places.kindEvent")}
      onPick={(choice) => { if (choice.kind === "event") setProject(choice.mention); }} onClose={() => { state.picker = ""; }} />
    {state.picker === "scheduled" && <PostScheduleSheet schedules={displayedSchedules} canSchedule={!guestAccount && !locked} at={state.scheduleAt}
      bufferNames={crossPublic ? crossChannels.filter((channel) => crossTargets.includes(channel.id) && !isDirect(channel.service)).map((channel) => channel.name || serviceName(channel.service)) : []}
      onSetTime={(at) => { state.scheduleAt = at; }} onClose={() => { setScheduleNew(false); state.picker = ""; }}
      nearby={nearbyPosts()} audience={state.audience} dayLimit={state.quota?.enforced ? state.quota.quotas.posts.day?.limit : undefined}
      onOpenPost={(postId) => {
        const row = document.querySelector(`[data-schedule="${CSS.escape(postId)}"]`);
        if (row) row.scrollIntoView({ block: "center" });
        else { state.picker = ""; openPanel({ kind: "post", id: postId }); }
      }} />}
  </>;

  return (<>
    <form ref={form} aria-label={t("composer.a11yCreatePost")} data-post-composer className="post-composer" onSubmit={(event) => { event.preventDefault(); void publish((REFINED && state.scheduleAt) || undefined); }}
      aria-busy={state.publishing || undefined} data-suspended={suspended || undefined}
      data-dragging={state.dragging || undefined} data-expanded={boxOpen || undefined} data-closed={closed || undefined}
      onBlur={(event) => {
        if (event.currentTarget.contains(event.relatedTarget)) return;
        // The pointer listeners collapse after an outside click and keep the composer open
        // for its own controls, including when Safari blurs the field on an internal click.
        if (pressing.current || stay.current) return;
        if (scrolledAway.current) collapseOutOfView(event.currentTarget);
        else state.textEngaged = false;
      }}
      onDragEnter={(event) => {
        if (!event.dataTransfer.types.includes("Files") || locked) return;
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
        attach(Array.from(event.dataTransfer.files));
      }}
      onPaste={(event) => {
        if (!event.clipboardData.files.length) return;
        attach(Array.from(event.clipboardData.files));
        if (!event.clipboardData.getData("text/plain")) event.preventDefault();
      }}
      onKeyDown={(event) => {
        if (event.key !== "Escape" || !state.picker || state.picker === "audience") return;
        event.stopPropagation();
        // The sheet closes here; the browser would otherwise hand the same Escape to the dialog around the box.
        event.preventDefault();
        const button = event.currentTarget.querySelector<HTMLButtonElement>("[aria-expanded=true]");
        state.picker = "";
        button?.focus();
      }}>
      {restriction && <div className="composer-notice composer-restriction" role="status" data-suspended-notice>
        <p><strong>{restriction}</strong></p>
        <p>{t("composer.restrictionDetails")}</p>
      </div>}
      {state.restored && <div className="composer-restored" role="status">
        <p className="composer-status">{t("composer.restored")}</p>
        <button type="button" className="text-button" onClick={discardDraft}>{t("composer.discardDraft")}</button>
      </div>}
      <label htmlFor={id} className="sr-only">{t("composer.labelYourPost")}</label>
      {audio && <div className="composer-audio">
        <DraftAudioPlayer audio={audio} />
        <button type="button" className="bottom-sheet-close composer-audio-close" disabled={locked}
          aria-label={t("composer.removeAudio")} onClick={() => {
            tick();
            uploads?.discard(audio.id);
            state.audio = undefined;
            state.audioTranscriptionFailed = false;
          }}>×</button>
      </div>}
      {audio && state.audioTranscriptionFailed && <p role="status">{t("composer.audioTranscriptError")}</p>}
      <PostBoxField text={state.text} networkText={crossPublic} channels={crossChannels} selected={crossSelected} problems={state.crossProblems}
        noteId={id + "-over"} open={boxOpen} closed={closed} onClose={REFINED && !closed && (keepOpen || ((expanded || hasDraft) && !state.publishing)) ? closeBox : undefined}>
      <textarea ref={field} id={id} className={REFINED ? "composer-field-surface over-limit-field" : "composer-field-surface"} placeholder={t("composer.placeholder")} rows={1} disabled={suspended}
        aria-invalid={overText || textFlagged || undefined} data-flagged={textFlagged || undefined}
        aria-describedby={textFlagged ? id + "-text-flag" : undefined}
        onFocus={() => {
          // Starting a post: fresh quota numbers (another device may have posted meanwhile).
          if (!state.textEngaged) void loadQuota();
          state.textEngaged = true;
          state.closed = false;
          if (live && !state.standing) void loadStanding();
        }}
        aria-controls={mention ? id + "-mentions" : undefined}
        onBlur={() => { setCaret(null); typingEndedAt.current = Date.now(); }}
        onSelect={(event) => setCaret(event.currentTarget.selectionStart)}
        onKeyDown={(event) => {
          if (!mention) return;
          if (event.key === "Escape") { event.stopPropagation(); setCaret(null); return; }
          if (!mentionRows.length) return;
          const index = Math.min(activeMention, mentionRows.length - 1);
          if (event.key === "ArrowDown" || event.key === "ArrowUp") {
            event.preventDefault();
            setActiveMention((index + (event.key === "ArrowDown" ? 1 : mentionRows.length - 1)) % mentionRows.length);
          } else if (event.key === "Enter" || event.key === "Tab") {
            event.preventDefault();
            pickMention(mentionRows[index]);
          }
        }}
        readOnly={state.publishing} value={state.text} onChange={(event) => {
          state.text = event.currentTarget.value;
          state.held = false;
          setCaret(event.currentTarget.selectionStart);
          setActiveMention(0);
        }} />
      </PostBoxField>
      {closed && <PostBoxKept media={state.media.length} audio={!!audio} poll={!!poll} linked={!!project} onOpen={() => field.current?.focus()} />}
      {mention && results && <MentionPicker id={id + "-mentions"} query={mention.query}
        spaces={results.spaces} events={results.events} projects={results.projects}
        active={activeMention} onHover={setActiveMention} onPick={pickMention} />}
      {project && <div className="composer-project-row">
        {linkedCover ? <img src={linkedCover} alt="" width={48} height={48} /> : <MentionIcon kind={project.kind} />}
        <strong>{project.name}</strong>
        <button type="button" className="button outline" onClick={() => setProject(null)} disabled={locked}
          aria-label={t(project.kind === "project" ? "composer.removeProject" : "places.pickerRemove", { name: project.name })}><Icon name="close" /></button>
      </div>}
      {textFlagged && <p id={id + "-text-flag"} className="composer-flag-note" data-flag-note="text">
        <strong>{t("composer.textFlagged", { category: flagLabel(state.flaggedText!.category) })}</strong>{" "}
        {state.flaggedText!.reason} {t("composer.textFlaggedFix")}
      </p>}
      {state.audioNotice && <BottomSheet heading={t("composer.publicAudioNoticeTitle")} className="composer-public-audio"
        onClose={() => { state.audioNotice = null; }}>
        <p>{t("composer.publicAudioNotice")}</p>
        <div className="composer-public-audio-choices">
          <button type="button" className="button primary" onClick={() => decidePublicAudio("audio")}>{t("composer.postWithAudio")}</button>
          <button type="button" className="button outline" onClick={() => decidePublicAudio("transcript")}>{t("composer.postTranscriptOnly")}</button>
          <button type="button" className="button" onClick={() => { state.audioNotice = null; }}>{t("common.cancel")}</button>
        </div>
      </BottomSheet>}
      {state.poll && state.picker !== "poll" && <button type="button" className="button outline composer-poll-edit"
        onClick={() => { setPollDraft(state.poll!); state.picker = "poll"; }}>{t("posts.pollPoll")}</button>}
      {state.picker === "poll" && pollDraft && <BottomSheet heading={t(REFINED ? "composer.askSomething" : "posts.pollPoll")} picture={<BarsArt />} tint="#24508f"
        onClose={() => { state.picker = ""; setPollDraft(null); }}
        footer={((button) => REFINED ? <MainButton icon="check" label={t(state.poll ? "common.done" : "posts.pollAdd")} {...button} />
          : <button type="button" className="button primary" {...button}>{t("common.done")}</button>)({
          disabled: locked || pollDraft.questions.some(({ prompt, options }) =>
            !prompt.trim() || options.filter((option) => option.trim()).length < 2),
          onClick: () => { state.poll = pollDraft; state.flaggedText = null; state.picker = ""; setPollDraft(null); },
        })}>
        <PostPollEditor poll={pollDraft} disabled={locked} requiresPublic={state.audience !== "public"}
          onChange={setPollDraft} onRemove={() => { state.poll = undefined; state.flaggedText = null; state.picker = ""; setPollDraft(null); }} />
      </BottomSheet>}
      {state.media.length || state.preparing.length ? <ul className="composer-media-list" aria-label={t("composer.a11yAttachments")}>
        {state.media.map((media, index) => <AttachmentPreview key={media.id} media={media} upload={uploadState(media.id)} ai={aiState(media.id)} disabled={locked}
          flagged={flagOf(media.id)} flagId={id + "-media-flag"}
          applying={applying.includes(media.id)} onOpen={() => setViewing(index)} onRemove={() => removeMedia(media.id)} />)}
        {state.preparing.map((tile) => <PreparingPreview key={tile.id} tile={tile} disabled={locked}
          onRemove={() => controllers.current.get(tile.id)?.abort()} />)}
      </ul> : null}
      {flaggedMedia && <p id={id + "-media-flag"} className="composer-flag-note" data-flag-note="media">
        <strong>{t("composer.mediaFlagged", { count: flaggedCount, category: flagLabel(flaggedMedia.category) })}</strong>{" "}
        {flaggedMedia.reason} {t("composer.mediaFlaggedFix", { count: flaggedCount })}
      </p>}
      {REFINED ? postBox : <div className="composer-tools" role="group" aria-label={t("composer.a11yTools")}>
        <input ref={files} hidden type="file" accept={POST_MEDIA_ACCEPT} multiple data-post-attachment onChange={chooseFiles} />
        {/* Photo and video: iOS Safari opens the camera with both modes for this accept list. */}
        <input ref={camera} hidden type="file" accept="image/*,video/*" capture="environment" onChange={chooseFiles} />
        <ComposerActionRow open={more} onOpen={setMore} disabled={locked} actions={[
          { icon: "file", label: t("composer.addAttachment"), disabled: working, run: () => { state.picker = ""; files.current?.click(); } },
          { icon: "poll", label: t(state.poll ? "posts.pollPoll" : "posts.pollAdd"), disabled: working, run: () => {
            setPollDraft(state.poll ?? { questions: [blankQuestion()] });
            state.picker = "poll";
          } },
          { icon: "sketch", label: t("composer.a11yAddSketch"),
            disabled: working || state.media.length >= MAX_POST_IMAGES || state.media.some(({ kind }) => kind === "video"),
            run: () => { state.picker = ""; setSketch(true); } },
          { icon: "project", label: t("composer.referenceProject"), run: () => {
            state.picker = "project";
            void backend().projects?.of("me").catch(() => undefined);
          } },
          ...(draftsApi ? [{ icon: "drafts" as const, label: t("composer.drafts"), run: () => { state.picker = ""; state.draftsOpen = true; } }] : []),
          { icon: "schedule", label: t("schedule.posts"), run: () => { setScheduleNew(false); state.picker = "scheduled"; } },
        ]}>
          <button type="button" className="composer-circle composer-audience" aria-haspopup="dialog"
            aria-label={t("composer.a11yAudience", { audience: audienceLabel })} title={audienceLabel}
            aria-controls={state.picker === "audience" ? id + "-picker" : undefined}
            aria-expanded={state.picker === "audience"} data-active={state.audience === "close" || undefined} disabled={locked}
            onClick={() => { state.picker = state.picker === "audience" ? "" : "audience"; }}>
            <AudienceIcon kind={state.audience} />
          </button>
          <button type="button" className="composer-circle" aria-label={t("composer.a11yAddLocation")}
            title={t("composer.a11yAddLocation")} aria-controls={state.picker === "location" ? id + "-picker" : undefined}
            aria-expanded={state.picker === "location"} data-active={!!location || undefined} disabled={locked}
            onClick={() => { state.picker = state.picker === "location" ? "" : "location"; }}><ComposerActionIcon icon="location" /></button>
          {!hasDraft &&
            <button type="button" className="composer-circle composer-camera" data-available={hasCamera || undefined}
              aria-label={t("composer.a11yTakePhoto")} title={t("composer.a11yTakePhoto")} disabled={working || suspended}
              aria-expanded={state.picker === "camera"} onClick={() => {
                if (matchMedia("(pointer: coarse)").matches) {
                  state.picker = "";
                  camera.current?.click();
                } else state.picker = state.picker === "camera" ? "" : "camera";
              }}><ComposerActionIcon icon="camera" /></button>}
            <button type="button" className="composer-circle composer-post-mic" aria-label={t("composer.recordAudio")}
              title={t("composer.recordAudio")} aria-expanded={state.picker === "audio"} disabled={working || suspended}
              onClick={() => { state.picker = state.picker === "audio" ? "" : "audio"; }}><ComposerActionIcon icon="microphone" /></button>
          {hasDraft && !pollBlocked && state.picker !== "audio" && !overText && !crossTextIssue
            && !state.publishing && !state.paidQuestion && !state.locating && !suspended && !flaggedMedia && !textFlagged
            && !(publicBlocked && state.audience === "public") && !overQuota &&
              <button type="submit" {...holdToSchedule} className="button primary composer-submit">{t("composer.post")}</button>}
        </ComposerActionRow>
      </div>}
      {bar && <div className="composer-posting">
        <div className="composer-bar composer-bar-large" role="progressbar" aria-label={t("composer.a11yPostingProgress")}
          aria-valuemin={0} aria-valuemax={100} aria-valuenow={bar.value} aria-valuetext={bar.label}>
          <span style={{ width: `${bar.value}%` }} />
        </div>
        <p className="composer-status" role="status">{bar.label}</p>
      </div>}
      {state.draftsOpen && draftsApi && <PostDrafts load={() => draftsApi.list()} synced={draftsApi.synced} current={state.draftId}
        busy={working || (draftsApi.synced && [...state.media, ...(state.audio ? [state.audio] : [])].some(({ id }) => !uploads?.handle?.(id)))}
        canStartNew={hasDraft} onOpen={openDraft} onDelete={deleteDraft} onNew={leaveDraft}
        onClose={() => { state.draftsOpen = false; }} />}
      {sketch && <SketchEditor onCancel={() => setSketch(false)} onDone={(file) => { setSketch(false); attach([file]); }} />}
      {state.picker === "audio" && <PostAudioRecorder onClose={() => { state.picker = ""; }}
        onRecorded={(clip, failed) => {
          if (state.audio) uploads?.discard(state.audio.id);
          state.text = appendTranscript(state.text, clip.transcript.text);
          state.audio = { ...clip, transcript: { text: "" } };
          state.audioTranscriptionFailed = failed;
          state.picker = "";
        }} />}
      {state.picker === "camera" && <CameraPreview onClose={() => { state.picker = ""; }} onPhoto={(photo) => {
        state.picker = "";
        attach([photo], true);
      }} />}
      {!REFINED && state.picker === "audience" && <BottomSheet id={id + "-picker"} className="composer-audience-sheet"
        heading={t("composer.chooseAudience")} onClose={() => { state.picker = ""; state.textEngaged = false; }}
        footer={<button type="button" className="button primary" onClick={() => { state.picker = ""; }}>{t("common.done")}</button>}>
        <div className="composer-audience-options">
          {audiences.map(([value, label]) => <button type="button" key={value} aria-pressed={state.audience === value}
            disabled={value === "public" && publicBlocked} aria-describedby={value === "public" && publicBlocked ? id + "-audience-paused" : undefined}
            onClick={() => { chooseAudience(value); if (value !== "public" || !crossOn) state.picker = ""; }}>
            <AudienceIcon kind={value} />{t(label)}
          </button>)}
        </div>
        {needsMeeting && <p id={id + "-audience-paused"} className="composer-status">{t("composer.needsMeeting")} {t("composer.needsMeetingDetails")}</p>}
        {paused && <p id={id + "-audience-paused"} className="composer-status">{t("composer.publicPausedDetails", { date: formatDate(state.standing?.public_posts_until) })}</p>}
        {crossOn && crossPublic && <CrosspostPicker id={id + "-crosspost"} channels={crossChannels} mode={crossMode} selected={crossSelected}
          kinds={state.media.map((item) => item.kind)} problems={state.crossProblems}
          onToggle={(channel, on) => chooseCross(on ? [...crossSelected, channel].slice(0, 10) : crossSelected.filter((c) => c !== channel))} />}
        {bufferAudioNote && <p className="composer-status">{t("composer.bufferAudioNote")}</p>}
        {crossTextIssue && <p className="composer-status" role="status">{crossTextIssue.text}</p>}
      </BottomSheet>}
      {bufferAudioNote && state.picker !== "audience" && <p className="composer-crosspost-summary">{t("composer.bufferAudioNote")}</p>}
      {!REFINED && crossPublic && state.picker !== "audience" && crossTargets.length > 0 && <p className="composer-crosspost-summary" data-crosspost-summary>
        {t(crossChannels.some((channel) => crossTargets.includes(channel.id) && isDirect(channel.service))
          ? (crossMode === "queue" ? "crosspost.alsoPostingDirectQueue" : "crosspost.alsoPostingDirect")
          : (crossMode === "queue" ? "composer.alsoPostingToQueue" : "composer.alsoPostingTo"), {
          services: crossChannels.filter((channel) => crossTargets.includes(channel.id)).map((channel) => serviceName(channel.service)).join(", "),
        })}
      </p>}
      {crossPublic && state.picker !== "audience" && crossNotes.map((note) => <p key={note} className="composer-crosspost-summary" role="status">{note}</p>)}
      {!REFINED && crossTextIssue && state.picker !== "audience" && <p className="composer-crosspost-summary" role="status">{crossTextIssue.text}</p>}
      {pausedNote && <div id={id + "-paused"} className="composer-notice" role="status" data-paused-notice>
        <p><strong>{t("composer.publicPaused", { date: formatDate(state.standing?.public_posts_until) })}</strong></p>
        <p>{t("composer.publicPausedPrivateOk")}</p>
      </div>}
      {needsMeeting && state.audience === "public" && !state.blocked && <div className="composer-notice" role="status" data-needs-meeting>
        <p><strong>{t("composer.needsMeeting")}</strong></p>
        <p>{t("composer.needsMeetingDetails")}</p>
      </div>}
      {state.picker === "project" && <BottomSheet heading={t("composer.yourProjects")} onClose={() => { state.picker = ""; }}>
        <div className="composer-picker">
        {ownProjects.length ? ownProjects.map((item) =>
          <button type="button" className="button outline" key={item.id} onClick={() => {
            setProject(projectMention(item)); state.picker = "";
          }}>{item.title}</button>
        ) : <p>{t("profile.projectsEmpty")}</p>}
      </div></BottomSheet>}
      {!REFINED && state.picker === "scheduled" && <MessageSchedule kind="post" compose={scheduleNew} canCompose={canSchedule}
        schedules={displayedSchedules} onCompose={async (at) => {
          if (!await publish(at)) throw new Error("scheduled_post_not_approved");
          // Owner, build 14: scheduled, the sheets close and Posts shows (Apple the same).
          setScheduleNew(false);
          state.picker = "";
        }} onClose={() => { setScheduleNew(false); state.picker = ""; }} />}
      {!REFINED && location && <span className="composer-location-chip">
        <button type="button" className="composer-location" aria-label={t("composer.a11yChangeLocation", { place: location.label })} disabled={locked}
          aria-expanded={state.picker === "location"} aria-controls={state.picker === "location" ? id + "-picker" : undefined}
          onClick={() => { state.picker = state.picker === "location" ? "" : "location"; }}>{location.label}</button>
        <button type="button" className="composer-location" aria-label={t("composer.a11yRemoveLocation", { place: location.label })}
          disabled={locked} onClick={removeLocation}><span aria-hidden="true">×</span></button>
      </span>}
      {/* Only the city or country (no lookup for the profile's), then the same place picker as
          "Where you met" (PlacePicker): nearby venues, search and the map. */}
      {!REFINED && state.picker === "location" && <BottomSheet id={id + "-picker"} className="composer-place" heading={t("composer.a11yChooseLocation")}
        onClose={() => { state.picker = ""; }}
        footer={<button type="button" className="button primary" onClick={() => { state.picker = ""; }}>{t("common.done")}</button>}>
        <div className="composer-picker">
          <button type="button" aria-pressed={location?.precision === "city"} disabled={!cityName && !pickedSpot}
            onClick={() => void chooseCity()}>{cityName ? t("composer.justCityNamed", { city: cityName }) : t("composer.justCity")}</button>
          <button type="button" aria-pressed={location?.precision === "country"} disabled={!country}
            onClick={() => country && chooseCountry(country)}>{country ? t("composer.countryNamed", { country: country.label }) : t("composer.country")}</button>
        </div>
        <PlacePicker purpose="post" value={state.place} onChange={(place) => void choosePlace(place)}
          inSheet startLocating={!state.location} photoPosition={photoPosition} gatherings={gatherings} fallback={choices.city?.point} />
        {state.place && !pickedSpot && <p className="composer-status" role="status">{t("composer.pinHint")}</p>}
        <p className="composer-status">{t("composer.osmNote")}</p>
      </BottomSheet>}
      {/* No general "public posts are checked" note while posting (owner decision, 29 Nov 2026):
          the legal pages say it; the blocked-post warning and AI labels stay. */}
      {state.blocked && <section className="composer-notice composer-blocked" aria-label={t("composer.a11yNotPublished")}>
        <div role="alert">
          <p><strong>{t("composer.violates", { category: blockedCategory })}</strong></p>
          {state.blocked.reason && <p>{state.blocked.reason}</p>}
          <p>{blockedHint}</p>
        </div>
        {state.blocked.statement && <StatementOfReasons statement={state.blocked.statement} noun="post" title={t("composer.whatThisMeans")}
          onAppeal={state.blockedId && backend().posts.appeal ? async () => { await backend().posts.appeal!(state.blockedId); } : undefined} />}
        <p><a href="/legal/guidelines" onClick={openGuidelines}>{t("composer.communityGuidelines")}</a></p>
        <div className="composer-picker">
          <button type="button" disabled={state.publishing || suspended} onClick={() => field.current?.focus()}>{t("composer.editTryAgain")}</button>
          <button type="button" disabled={state.publishing} onClick={discardDraft}>{t("composer.discardPost")}</button>
        </div>
      </section>}
      {characters >= POST_TEXT_COUNTER_FROM && <p className="composer-status composer-count" data-over={overText || undefined}
        role={overText ? "alert" : undefined} aria-live="polite">
        {overText
          ? t("composer.overLimit", { count: characters - POST_TEXT_LIMIT, limit: formatNumber(POST_TEXT_LIMIT) })
          : t("composer.counter", { count: formatNumber(characters), limit: formatNumber(POST_TEXT_LIMIT) })}
      </p>}
      {quotaText && !overQuota && <p className="composer-status composer-quota" data-quota>{quotaText}</p>}
      {overQuota && engaged && !state.publishing && <p className="composer-notice composer-quota-reached" role="status">{limitMessage(overQuota, state.quota, state.media.some(({ kind }) => kind === "video"))}</p>}
      {state.paidQuestion && <section className="composer-notice composer-paid" aria-label={t("composer.paidQuestion")} data-paid-question>
        <p><strong>{t("composer.paidQuestion")}</strong></p>
        <p>{t("composer.paidExplain")}</p>
        <div className="composer-picker">
          <button type="button" disabled={state.answeringPaid} onClick={() => void answerPaid(true)}>{t("composer.paidYes")}</button>
          <button type="button" disabled={state.answeringPaid} onClick={() => void answerPaid(false)}>{t("common.no")}</button>
        </div>
      </section>}
      {state.held && <p className="composer-status composer-held" role="status">{t("composer.held")}</p>}
      {guidelines && <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} />}
      {state.locating && <p className="composer-status" role="status">{state.locating}</p>}
      {state.error && <p className="composer-status" role="alert">{state.error}</p>}
    </form>
    {viewing >= 0 && state.media.length > 0 && <ComposerMediaPreview media={state.media} index={viewing} applying={applying}
      original={(mediaId) => originals.current.get(mediaId) ?? (() => {
        const item = state.media.find(({ id }) => id === mediaId);
        return item && !item.document ? { source: item.file, edit: null } : undefined;
      })()}
      onEdit={locked ? undefined : editMedia} onClose={() => setViewing(-1)} />}
    </>
  );
}
