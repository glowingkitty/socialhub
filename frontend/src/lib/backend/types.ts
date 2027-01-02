import type { EventItem, SpaceItem } from "../types";
import type { PushApi } from "../web-push";
import type { PostQuota } from "../post-quota";
/**
 * The data boundary between the React UI and its data source.
 *
 * Two implementations, chosen at build time by `VITE_BACKEND_MODE` (see `./mode.ts`):
 * - `fixtures` (default, the public demo): browser-local example data in `demo.ts`.
 * - `real` (hidden test build): the shared Rust client core compiled to WebAssembly, running in
 *   a dedicated Worker (`core.worker.ts`). All crypto, sync, journal and auth logic lives in the
 *   core; this layer only maps shapes and moves bytes.
 *
 * The Apple app mirrors this boundary in `apple/SocialHubKit/Sources/SocialHubKit/Backend.swift`.
 */
import type { ContactDraft } from "../demo";
import type { Comment, ModerationStatement, Post, PostLocation, PostStatus, SavedContact } from "../types";
import type { PreparedPostMedia } from "../demo-post-media";

export type BackendMode = "fixtures" | "real";

/** The private profile's shared fields (core `profile_shared_set`, docs/specs/private-profile.md). */
export interface SharedProfile {
  filter_profile?: import("../people-filters").PeopleFilterProfile | null;
  name?: string | null;
  username?: string | null;
  photo?: string | { mime: string; data: string } | null;
  accounts?: CoreAccount[];
  phone?: string | null;
  email?: string | null;
  home_city?: CorePlace | null;
  /** Read only: a mirror of the own home address for older apps; it is not a shared field (`homeAddress`). */
  home_address?: CorePlace | null;
  note?: string | null;
  /** Private interests (end-to-end encrypted with the rest of the private profile). */
  interests?: { ids?: string[]; custom?: string[] } | null;
  /** About me story: the private items, anchored to the public item they follow (lib/about-story.ts). */
  story?: import("../about-story").WireStoryItem[] | null;
  /** Where the owner is shown (people-location.md); kept beside `shared` in the envelope. */
  location?: SharedLocation | null;
}

/** Shared location in the private profile (core `profile_location_set`): names only, never coordinates. */
export interface SharedLocation {
  city: string;
  area?: string;
  country?: string;
  source: "home" | "device" | "manual";
  at?: number;
}

/** `status` from the core: who is signed in on this device. */
export interface CoreStatus {
  signed_in: boolean;
  anonymous?: boolean;
  guest_online?: boolean;
  /** `signing_public_key`: the identity's public key, the source of its generated avatar. */
  account: { id: string; username: string; signing_public_key?: string } | null;
  email: string | null;
  device_id: string;
}

/** A place in the core's display shape (decimal coordinates). */
/** The own home address (display form) and who sees it. */
export interface HomeAddressView { address: CorePlace | null; visibility: import("../types").HomeVisibility }
export interface CorePlace {
  name?: string;
  label?: string;
  address?: string;
  street?: string;
  housenumber?: string;
  postcode?: string;
  city?: string;
  country?: string;
  date?: string;
  source?: string;
  /** A met place that is a SocialHub space or event (met only). */
  space_id?: string;
  event_id?: string;
  latitude?: number;
  longitude?: number;
}
export interface CoreAccount {
  id?: string;
  platform: string;
  kind?: string;
  raw: string;
  href?: string;
  label?: string;
  handle?: string;
  phone?: string;
  note?: string;
  via?: string;
  added_at?: number;
}
/** `contact_show` / `contacts` item (`contact_model::view` in the core). */
export interface CoreContact {
  imported?: boolean;
  background?: string | null;
  id: string;
  name: string;
  phone: string | null;
  email: string | null;
  notes: string | null;
  birthday?: import("../birthdays").BirthdayDay | null;
  relationship: "met" | "close_friend" | "contact";
  messenger_order?: string[];
  photo: { object_id: string; size: number; mime: string } | null;
  accounts: CoreAccount[];
  home_cities: CorePlace[];
  home_address: CorePlace | null;
  met: CorePlace | null;
  created_at: string | null;
  updated_at: string | null;
  revision?: number | null;
  sync: "synced" | "pending";
}
/** The form the core diffs against the stored contact (`contact_form.rs`). */
export interface CoreContactForm {
  name: string;
  phone: string;
  email?: string;
  notes?: string;
  birthday?: import("../birthdays").BirthdayDay | null;
  relationship?: "met" | "close_friend";
  messenger_order?: string[];
  home_cities: CorePlace[];
  home_address: CorePlace | null;
  met: CorePlace | null;
  accounts: CoreAccount[];
}
export interface CorePost {
  id: string;
  author: string;
  author_id: string;
  /** The verified author's public signing key (their generated avatar). */
  author_key?: string;
  created_at: string;
  text?: string;
  visibility?: "public" | "private";
  body_access?: string;
  audience_kind?: "met" | "close";
  location?: { precision: "city" | "country" | "exact"; label: string; lat_e6: number; lon_e6: number } | null;
  likes?: number;
  liked?: boolean;
  /** Media descriptors (the manifests with keys stay in the core). */
  media?: import("../demo-post-store").RemoteMediaItem[] | null;
  /** Public media labels from the server: `index` is the media item index, `ai` the verdict. */
  labels?: { index: number; ai_generated?: number; ai: boolean }[] | null;
  /** Own posts only: the server's state and the moderation reason of a public post. */
  status?: string | null;
  moderation?: { outcome?: string; category?: string; reason?: string; statement?: ModerationStatement; needs_paid_promotion_answer?: boolean } | null;
  /** Edits: 0 for the original; `edited_at` once an edit applied. */
  revision?: number;
  edited_at?: string | null;
  profile_pinned_at?: string | null;
  poll?: import("../types").PostPollDefinition;
  paid_partnership?: boolean;
  /** Own removed posts: the appeal against the removal. */
  appeal?: { id: string; status: string } | null;
  /** Comments: whether the commenter has met the post's author (computed by the core). */
  met_author?: boolean;
  parent_id?: string | null;
  /** Own met or close-friends posts: whether share links are active. */
  shared_by_link?: boolean;
  /** Own public posts: where they were cross-posted through Buffer (author only). */
  crossposts?: import("../crosspost").Crosspost[];
  crosspost_links?: import("../types").CrosspostLink[];
}
export interface CoreSyncResult {
  pulled: number;
  pushed: number;
  pending: number;
  conflicts: unknown[];
  contacts: number;
}

/** Contacts: what the UI's add/edit/delete flows call. */
export interface ContactsBackend {
  setBackground(id: string, file?: Blob): Promise<void>;
  /** Create (no id) or update a contact. `draft.photo` is a new image to store. */
  save(draft: ContactDraft, id?: string): Promise<SavedContact>;
  importLocal(draft: ContactDraft, id?: string): Promise<SavedContact>;
  remove(id: string): Promise<void>;
}
/** Posts: publishing from the composer (the feed itself is read from `demo.posts`). */
export type PublishAudience = "public" | "met" | "close";

export interface CorePerson {
  filter_profile?: import("../people-filters").PeopleFilterProfile | null;
  id: string;
  username: string;
  /** A guest (no account; docs/specs/account-free.md). */
  anonymous?: boolean;
  /** Public signing key (every server person view): the generated avatar (docs/specs/generated-avatars.md). */
  signing_public_key?: string;
  /** Username received end-to-end encrypted from this person (peer card), if any. */
  card_name?: string | null;
  /** Groups: the name they gave when joining through the invite link (end-to-end encrypted). */
  group_name?: string | null;
  /** Public interests from the person's public profile (docs/specs/interests.md). */
  interests?: { ids?: string[]; custom?: string[] } | null;
  /** How a connection introduces themselves (their private name, end-to-end encrypted card). */
  private_name?: string | null;
}
export interface CoreConnection {
  peer: CorePerson;
  close: boolean;
  /** When the connection was made (ISO), if the server sent it. */
  connected_at?: string | null;
}
/** A group photo, prepared on this device (`prepareProfilePhoto`): ≈480 px and ≈1280 px. */
export interface GroupPhoto { thumb: Blob; large: Blob }
/**
 * Group chats (docs/specs/group-chats.md). The demo keeps them in this browser
 * (lib/group-chats.ts); accounts go through the shared core (MLS, sealed name/photo).
 */
export interface GroupBackend {
  /** The guidelines check of a name; resolves to the normalized name, rejects with the reason. */
  checkName(name: string): Promise<string>;
  /** Creates the group and returns its chat id. `personIds` are app person ids. */
  create(name: string, personIds: string[], photo?: GroupPhoto): Promise<string>;
  add(chatId: string, personIds: string[]): Promise<void>;
  remove(chatId: string, personId: string): Promise<void>;
  leave(chatId: string): Promise<void>;
  rename(chatId: string, name: string): Promise<void>;
  setPhoto(chatId: string, photo: GroupPhoto | null): Promise<void>;
  setAdmin(chatId: string, personId: string, admin: boolean): Promise<void>;
  /** The group's invite link for its admins (docs/specs/group-invite-links.md), or null. */
  inviteLink(chatId: string): Promise<import("../group-invite").GroupInviteLink | null>;
  /** Create the link or, with `reset`, replace it (the old one stops working at once). Admins. */
  createInviteLink(chatId: string, options?: { reset?: boolean; expiresInDays?: number; maxJoins?: number; approval?: boolean }): Promise<import("../group-invite").GroupInviteLink>;
  /** Change the expiry (days, 0 = never) or the most joins (0 = no limit). Admins. */
  updateInviteLink(chatId: string, options: { expiresInDays?: number; maxJoins?: number; approval?: boolean }): Promise<import("../group-invite").GroupInviteLink>;
  /** Turn the link off at once. Admins. */
  revokeInviteLink(chatId: string): Promise<void>;
  /** What an invite link shows before joining (no identity needed). */
  inspectInvite(link: import("../group-invite").GroupInvite): Promise<import("../group-invite").GroupInvitePreview>;
  /**
   * Join through a link: asks, waits until a member's device adds this device to the encrypted
   * group, announces the join, and resolves to the chat id. `onWaiting` fires while it waits.
   */
  joinInvite(link: import("../group-invite").GroupInvite, onWaiting?: (reason: import("../group-invite").JoinWaiting) => void): Promise<string>;
  /** Admins: accept a join request (approval on); this device adds the person when there's room. */
  approveJoin(chatId: string, requestId: string): Promise<void>;
  /** Admins: decline a join request. */
  declineJoin(chatId: string, requestId: string): Promise<void>;
}
/** A message's part (`text`, `voice-0`, `pdf-0`) or a call's summary, to share with the chat. */
export type SharedSummaryRecord =
  | { target: string; part: string; text: string; model: import("../types").SummaryModel; again: boolean }
  | { call: string; text: string; model: import("../types").SummaryModel; again: boolean };

export interface ChatBackend {
  refresh(): Promise<void>;
  create(personId: string): Promise<string>;
  /**
   * Deletes the chat on all of this account's devices (docs/specs/chat-reminders.md "Deleting a
   * chat"): gone from the list, no reply or manual reminder, until someone writes again.
   */
  remove?(id: string): Promise<void>;
  /**
   * "Clear chat" for everyone in it, on all their devices (core op `chat_clear`,
   * docs/specs/chat-clear.md): an encrypted clear line up to the newest message here.
   */
  clear?(id: string): Promise<void>;
  /**
   * Mutes the chat on every device and for pushes (core op `chat_mute`): an ISO time, "always",
   * or null to unmute. Accounts only; guests and the demo keep the mute in this browser.
   */
  mute?(id: string, until: string | null): Promise<void>;
  groups?: GroupBackend;
  /**
   * Shares an AI summary made on this device with everyone in the chat, end-to-end encrypted
   * (core `message_summary_record` / `call_summary_record`); then the chat is read again.
   */
  shareSummary?(chatId: string, summary: SharedSummaryRecord): Promise<void>;
  /** Starts only the local encrypted read, allowing navigation and disk access to overlap. */
  readLocal?(id: string): Promise<boolean>;
  read(id: string): Promise<void>;
  /** A bounded, ascending page from this device's encrypted journal, available offline. */
  page?(id: string, query: { before?: string; after?: string; around?: string; pinned?: boolean; unreadAfter?: number; unreadFromDevice?: boolean; related?: string[]; limit: number }): Promise<import("../types").Message[]>;
  /** `messageId`: the local bubble's id (a UUID v4); the sent message keeps it (docs/specs/chat-sending.md). */
  send(id: string, text: string, file?: File, replyTo?: string, preview?: import("../types").LinkPreview, mentions?: import("../types").MessageMention[], messageId?: string, signal?: AbortSignal, pictureReply?: PictureReply,
    /** A shared post, event, space or project (docs/specs/chat-shared-items.md). */
    shared?: import("../types").SharedItem, place?: import("../chat-place").ChatPlace): Promise<void>;
  messageAction?(id: string, action: import("../types").MessageAction): Promise<void>;
  forwardMessage?(id: string, message: string, destination: string): Promise<void>;
  download(chatId: string, messageId: string, name: string): Promise<void>;
  /**
   * Photos and videos (docs/specs/chat-media.md): upload every size of the prepared items in
   * this chat's scope (progress per chunk), then send one message with them. Accounts only.
   */
  cancelSend?(chatId: string, messageId: string, items: import("../chat-media").ChatItem[], submitted: boolean): Promise<boolean>;
  /** Whether this device is in the chat and can send; joins if it was added meanwhile. No request when it is. */
  ready?(chatId: string): Promise<boolean>;
  sendMedia?(chatId: string, text: string, items: import("../chat-media").ChatItem[], progress: (done: number, total: number) => void, options?: { expiry?: import("../types").ChatMediaPolicy; replyTo?: string; messageId?: string; signal?: AbortSignal; onSubmit?: () => void }): Promise<string>;
  /** A sticker from the app's packs (its id travels encrypted; each side draws its own artwork). */
  sendSticker?(chatId: string, sticker: import("../types").MessageSticker, messageId?: string, signal?: AbortSignal): Promise<void>;
  /** This device showed the chat up to `through` (a server sequence): the read receipt, while on. */
  markRead?(chatId: string, through: number): Promise<void>;
  /**
   * Read receipts (docs/specs/chat-receipts.md): "default" for one-to-one chats without their own
   * choice, "chat" for one one-to-one chat (null: follow the default), "group" (admins).
   */
  setReadReceipts?(scope: "default" | "chat" | "group", chatId: string | undefined, on: boolean | null): Promise<void>;
  readReceiptDefault?(): Promise<boolean>;
  /** Rough last seen (docs/specs/last-seen.md): this account's switch, mutual, on by default. */
  lastSeenSetting?(): Promise<boolean>;
  setLastSeen?(on: boolean): Promise<void>;
  /**
   * Media sync (docs/specs/media-sync.md): thin wrappers of the core's `media_*` ops. The browser
   * never acknowledges (`media_ack` is for native devices) and never serves requests.
   */
  mediaSync?: MediaSyncBackend;
  /** One size of a received photo or video, decrypted (`410` once expired). */
  media?(chatId: string, messageId: string, index: number, part: import("../chat-media").ChatMediaPart): Promise<Blob>;
  /**
   * Transcripts this account's app made on a device for received voice messages that came
   * without one (end-to-end encrypted owner records), keyed `messageId/index`. Accounts only.
   */
  voiceTranscripts?(chatId: string): Promise<Record<string, import("../types").VoiceTranscript>>;
  /** Saves this account's rough browser transcript, end-to-end encrypted (docs/specs/voice-transcription.md "Web"). */
  saveVoiceTranscript?(chatId: string, messageId: string, index: number, transcript: import("../types").VoiceTranscript): Promise<void>;
}
/** Auto-download per type and network (`true`: downloads by itself); the core's `default_settings`. */
export type AutoDownloadType = "voice" | "photo" | "video" | "file";
export type AutoDownloadSettings = Record<AutoDownloadType, { wifi: boolean; cellular: boolean }>;
export interface MediaDevices { native: boolean; native_devices: number; devices: number; retention_days: number }
export interface MediaItemRef { chat: string; message: string; index: number }
export interface MediaSyncBackend {
  /** `media_policy`: whether an item downloads by itself, and the default settings. */
  policy(args: { kind: string; size: number; network: "wifi" | "cellular" | "offline"; settings: Partial<AutoDownloadSettings>; known: boolean }): Promise<{ policy: "auto" | "tap"; defaults: AutoDownloadSettings }>;
  /** `media_device_seen {native: false}`: register this browser (the core sends it once a day). */
  deviceSeen(): Promise<MediaDevices>;
  /** `media_requested`: this browser asked the account's native devices and is still waiting. */
  requested(item: MediaItemRef): Promise<boolean>;
  /** `media_request`: ask the account's native devices for items whose server copy is gone. */
  request(items: MediaItemRef[]): Promise<void>;
  /** `media_refills_apply`: refills that arrived (`media` then returns their bytes). */
  refillsApply(): Promise<MediaItemRef[]>;
}
/** What a person can report and why (matches the server's reasons). */
export type ReportReason = "harassment" | "hate" | "threat" | "violence" | "sexual" | "child_safety" | "self_harm" | "disinformation" | "toxic" | "spam" | "other" | "sextortion" | "intimate_image" | "fake_image" | "impersonation";
export interface ReportTarget { kind: "post" | "profile" | "message" | "message_request"; id: string; reason: ReportReason; note?: string; text?: string; chatId?: string; /** Message reports: decrypted images as evidence (base64 PNG/JPEG/WebP, at most four). */ images?: string[] }
/** An account's strikes and restrictions (`moderation_status`, or `moderation.strikes` of a post). */
export interface ModerationStanding {
  active_strikes: number;
  strikes: ModerationStrike[];
  public_posts_until: string | null;
  suspended_until: string | null;
  /** Suspended (after a third strike, until a person has reviewed it). */
  suspended?: boolean;
  review_pending?: boolean;
  /** Statements of reasons for the account's restrictions (public pause, suspension). */
  restrictions?: ModerationStatement[];
  /** What one more strike would lead to. */
  next: "warning" | "public_pause" | "suspension";
  /** The next step for the active strikes in plain words ("" when none). */
  next_step?: string;
  /** Frozen at once for a verified threat, until a person lifts it; one review request per freeze. */
  freeze?: AccountFreeze | null;
  /** Hidden posts and comments of the last 30 days (a confirmed report): shown in-app once. */
  notices?: ModerationNotice[];
}
export interface AccountFreeze {
  id: string;
  category: string;
  created_at: string;
  /** The one review request: not asked yet, waiting, or decided against. */
  review: "open" | "rejected" | null;
  can_request_review: boolean;
}
/** A post or comment of yours was reported and hidden (docs/specs/posting.md "Strikes"). Never names who reported it. */
export interface ModerationNotice {
  id: string;
  kind: "post_hidden" | "comment_hidden" | "message_strike" | "account_frozen";
  post_id: string;
  category: string;
  reason?: string;
  created_at: string;
  seen: boolean;
  /** Where it opens: the own profile with the post pinned, or Settings → Moderation status. */
  link: string;
}
export interface ModerationStrike {
  id?: string;
  post_id?: string | null;
  category: string;
  reason: string;
  created_at: string;
  expires_at: string;
  /** The latest appeal's state ("pending", "upheld", "rejected"), if any. */
  appeal?: string | null;
  /** When a person decided that appeal (never who). */
  appeal_decided_at?: string | null;
  statement?: ModerationStatement;
  /** What it came from: repeated rejected posts (`attempt`), a confirmed report, or an interest tag. */
  source?: "attempt" | "report" | "message" | "tag" | string;
  /** Attempt strikes: how many rejected posts it stands for (3 within 7 days, or 1 for a threat). */
  attempts_counted?: number;
}
/** Report categories (the DSA reason; docs/specs/posting.md "Reports"). */
export type ReportCategory = "harassment" | "hate" | "threat" | "violence" | "sexual" | "spam" | "other" | "sextortion" | "intimate_image" | "fake_image" | "impersonation" | "child_safety";
/** What a removal request (DSA Art. 16 notice, open to anyone) can be about. */
export type RemovalReason = "sextortion" | "intimate_image" | "fake_image" | "impersonation" | "child_safety" | "illegal_content";
/** A removal request from anyone, signed in or not (`removal_request` in the core). */
export type CatalogRemovalReason = "place_owner" | "wrong_information" | "privacy" | "image_copyright" | "other";
export interface RemovalTarget { kind: "space" | "event" | "space_photo"; id: string }
export interface RemovalRequest {
  /** A link to the content, or where it is. */
  about: string;
  target?: RemovalTarget;
  reason: RemovalReason | CatalogRemovalReason;
  explanation: string;
  /** Used only to confirm receipt and to answer. */
  email: string;
  goodFaith: boolean;
}
export interface RemovalReceipt { id: string; status: "received"; message?: string }
/** The immediate answer to a report of a post or comment. */
export interface ReportAnswer {
  id: string;
  result: "removed" | "allowed" | "review" | "unavailable";
  category?: string;
  reason?: string;
  message?: string;
  /** Server timestamp of the reporter's original report. */
  reported_at?: string;
  /** The same version was checked before: this is that answer (no new check). */
  stored?: boolean;
  hidden?: boolean;
}
/** What `post_edit` answers: `applied: false` keeps the previous version. */
export interface EditResult {
  status: "published" | "blocked" | "held" | string;
  applied: boolean;
  revision?: number;
  statement?: ModerationStatement;
  moderation?: PostModeration;
}
/** A comment sent: public ones are checked before they appear. */
export interface ReplyResult {
  id: string;
  status: "published" | "pending_moderation" | "held" | "blocked" | string;
  statement?: ModerationStatement;
  moderation?: PostModeration;
}
/** The automatic check of a public post, as `post` returns it. */
export interface PostModeration {
  outcome?: string;
  category?: string;
  reason?: string;
  violation?: boolean;
  /** The account's standing (never shown in the composer: strikes are private, see Settings). */
  strikes?: ModerationStanding;
  statement?: ModerationStatement;
  /** What was flagged: the text and/or media by index in the order they were sent. */
  flagged?: { text: boolean; media: number[] };
  /** Whether this rejected attempt added a strike (never shown in the composer). */
  attempt?: { strike: boolean };
}
export interface PublishResult {
  id: string;
  /** `needs_paid_promotion_answer`: a public post that looks like paid promotion waits for the
   *  author's yes or no (`setPaidPartnership`); a nudge, never a block. */
  status?: PostStatus | "published" | "scheduled" | "needs_paid_promotion_answer";
  reason?: string;
  moderation?: PostModeration;
}
/** Where a post is on its way: the composer turns this into one progress bar. */
export type PublishProgress =
  | { stage: "uploading"; done: number; total: number; file: number; files: number }
  | { stage: "checking" }
  | { stage: "sending" };
/** One attachment's background upload (real backend). */
export interface MediaUploadState {
  phase: "waiting" | "uploading" | "uploaded" | "failed";
  /** Chunks sent / chunks of the file (1 MiB each). */
  done: number;
  total: number;
  error?: string;
}
/**
 * Composer attachments upload in the background as soon as they are prepared, one file at a
 * time, so pressing Post usually only waits for the check. Removing an attachment discards it.
 */
export interface MediaUploads {
  /** Start uploading (no-op if this item is already known or nobody is signed in). */
  add(item: PreparedPostMedia): void;
  state(id: string): MediaUploadState | undefined;
  subscribe(listener: () => void): () => void;
  /** Cancel and delete one upload. */
  discard(id: string): void;
  /** Cancel and delete every upload of the draft. */
  discardAll(): void;
  /**
   * The AI-generated check of an uploaded item of a PUBLIC draft (owner decision, 29 Nov 2026):
   * started by the composer right after the upload, never for Met or close-friends drafts.
   */
  checkAi?(id: string): void;
  /** Forget the item's check result (the draft became Met or close friends). */
  clearAi?(id: string): void;
  ai?(id: string): MediaAiCheck | undefined;
  /** The handle of an uploaded item (a synced draft names its media by these). */
  handle?(id: string): string | undefined;
  /** Whether the item was uploaded with the AI marker. */
  marked?(id: string): boolean;
  /** An item of an opened synced draft, already stored under `handle`. */
  adopt?(item: PreparedPostMedia | import("../post-audio").PreparedPostAudio, handle: string, marked?: boolean): void;
  /** Stop tracking an item without deleting anything on the server (a synced draft keeps it). */
  forget?(id: string): void;
}
/** One unfinished post in the list of drafts (docs/specs/posting.md "Drafts"). */
export interface DraftSummary {
  id: string;
  revision: number;
  text: string;
  audience: PublishAudience;
  media: number;
  audio: boolean;
  poll: boolean;
  updatedAt: number;
}
export type DraftContent = Omit<import("../post-draft-store").StoredPostDraft, "savedAt" | "draftId" | "revision">;
/**
 * Several unfinished posts: an account's are end-to-end encrypted and synced between its devices
 * through the core; the demo and guests keep theirs in this browser.
 */
export interface PostDrafts {
  synced: boolean;
  list(): Promise<DraftSummary[]>;
  /** The draft with its media ready to show (and, synced, already uploaded). */
  open(id: string): Promise<{ id: string; revision: number; draft: DraftContent; marked: Record<string, boolean> }>;
  /**
   * Store the draft on top of `revision` (0: new). Synced: media still uploading are left out until
   * they are done; `forked` when another device changed or deleted it meanwhile (this version was
   * kept as a new draft), `dropped` media whose stored copies are gone.
   */
  save(id: string | undefined, revision: number, draft: DraftContent): Promise<{ id: string; revision: number; forked: boolean; dropped: number; droppedIds?: string[] }>;
  remove(id: string): Promise<void>;
}
/** The upload-time AI check of one item; a failure shows nothing (posting checks again). */
export type MediaAiCheck = { phase: "checking" } | { phase: "done"; ai: boolean } | { phase: "failed" };
export interface PostsBackend {
  schedules?: () => Promise<import("../scheduled-messages").MessageSchedules>;
  scheduleBuffer?: (id: string, channels: string[]) => Promise<boolean>;
  get?(id: string): Promise<import("../types").Post | null>;
  /** A post shared into a chat, as this reader may see it now (docs/specs/chat-shared-items.md). */
  sharedPost?(id: string): Promise<import("../shared-items").SharedPostState>;
  refresh?: () => Promise<void>;
  poll?: (id: string) => Promise<import("../types").PostPollResults>;
  voteInPoll?: (id: string, answers: number[]) => Promise<import("../types").PostPollResults>;
  /** Synced drafts (accounts only). */
  drafts?: PostDrafts;
  /** `draftId`: the synced draft this post finishes (removed on every device once posted). */
  publish(post: { poll?: import("../types").PostPollDefinition; text: string; audience: PublishAudience; location?: PostLocation; media?: PreparedPostMedia[]; audio?: import("../post-audio").PreparedPostAudio; paidPartnership?: boolean; scheduleAt?: string; draftId?: string },
    progress?: (progress: PublishProgress) => void): Promise<PublishResult | string | undefined>;
  /**
   * Report a post or comment by category and get the answer at once (picking the category is
   * the confirmation). `hide: false` keeps it in this feed; `hide` hides it afterwards.
   */
  postReportReceipt?: (target: { id: string; revision?: number }) => Promise<ReportAnswer | null>;
  reportPost?: (target: { id: string; parent?: string; text: string; revision?: number }, category: ReportCategory, hide?: boolean) => Promise<ReportAnswer>;
  /** The reporter disagrees: a person looks at the report. */
  requestHumanReview?: (reportId: string, note?: string) => Promise<void>;
  /** Hide a post (or comment) for this account. */
  hide?: (target: { id: string; parent?: string }) => Promise<void>;
  /** Edit one's post (text and place; comments: text). A public edit is checked first. */
  editHistory?: (post: Post) => Promise<import("../types").PostEditVersion[]>;
  edit?: (post: Post, changes: { text?: string; location?: PostLocation | null }) => Promise<EditResult>;
  /** Delete a comment: the post's author any comment under it, a commenter their own. */
  deleteComment?: (post: Post, comment: Comment) => Promise<void>;
  /** Appeal a removal or strike of one's own post: a person reviews it. */
  appeal?: (postId: string, note?: string) => Promise<{ status: string }>;
  /** Set or clear the paid partnership label (also the answer a waiting post needs). */
  setPaidPartnership?: (postId: string, paid: boolean) => Promise<{ status?: string }>;
  /** Background uploads of composer attachments (real backend only). */
  uploads?: MediaUploads;
  /** Strikes and restrictions of the signed-in account; null without an account. */
  moderation?: () => Promise<ModerationStanding | null>;
  /** Ask for a human review of the account's freeze, once per freeze (`moderation_freeze_review`). */
  freezeReview?: (note: string) => Promise<void>;
  /** Mark hidden-post notices as seen (`moderation_notices_seen`). */
  noticesSeen?: (ids: string[]) => Promise<void>;
  /** What is left of the plan's posting quotas (`post_quota`); null without an account. */
  quota?: () => Promise<PostQuota | null>;
  /** Delete one's own post. */
  remove?: (post: Post) => Promise<void>;
  /** Report a post, profile or chat message; a reported post is hidden for the reporter. */
  report?: (target: ReportTarget) => Promise<{ restricted: boolean }>;
  /** One person's posts as this account may see them (profile Posts tab). */
  setProfilePin?: (id: string, pinned: boolean) => Promise<string | null>;
  authorPosts?: (personId: string) => Promise<Post[]>;
  hasOlder?: () => boolean;
  loadOlder?: () => Promise<void>;
  like?: (post: Post) => Promise<void>;
  replies?: (post: Post) => Promise<Comment[]>;
  reply?: (post: Post, text: string) => Promise<ReplyResult | void>;
  /** Change who can see one's own post (any direction); to public it is checked first. */
  changeAudience?: (post: Post, audience: Post["audience"]) => Promise<PublishResult>;
  /**
   * The link to share a post: public posts for anyone; met or close-friends posts only for the
   * author, with the content key in the fragment (`/s/<token>#k=<key>`).
   */
  shareLink?: (post: Post) => Promise<string>;
  /** Stop every share link of one's own post (it is re-encrypted with a new key). */
  stopSharing?: (post: Post) => Promise<void>;
  /** Open a post shared by link on this device; null when the link no longer works. */
  openShared?: (token: string, key: string) => Promise<import("../shared-post").SharedPost | null>;
}
/**
 * Chat reminders for signed-up accounts (docs/specs/chat-reminders.md): manual reminders synced
 * end-to-end encrypted, the reply reminder delay, and this browser's push subscription.
 */
export interface RemindersBackend extends PushApi {
  /** Signed in with an account (guests and the demo keep reminders in this browser). */
  available(): boolean;
  /** Pulls manual reminders from the encrypted record into the chat list. */
  refresh(): Promise<void>;
  /** Sets, moves or (null) removes a reminder. `done`: it fired, so reply reminders stay paused. */
  set(chatId: string, at: string | null, done?: boolean): Promise<void>;
  delay(): Promise<number | null>;
  setDelay(minutes: number | null): Promise<void>;
  /** Manual reminder id → chat id, for the service worker's snapshot. */
  wakes(): Record<string, string>;
  /**
   * "Send test notification" (docs/specs/push-notifications.md): one push to every device of
   * the account; `endpoint` marks this browser in the answer.
   */
  pushTest(endpoint?: string): Promise<import("../push-test").PushTestWire>;
  /** Which content notifications the account gets (core op `notification_settings`). */
  notificationSettings?(): Promise<NotificationSwitches>;
  /** Saves all five switches (core op `notification_settings_set`); answers the saved ones. */
  setNotificationSettings?(settings: NotificationSwitches): Promise<NotificationSwitches | null | undefined>;
}
/** Settings → Notifications: the five content switches (all default on; spec "Who gets what"). */
export interface NotificationSwitches { messages: boolean; groups: boolean; calls: boolean; likes: boolean; comments: boolean }
/** The own public profile fields (docs/specs/message-requests.md); the city centre is city-level. */
/** A messenger link the owner marked public (shown to everyone on the public profile). */
export interface PublicLink { platform: "signal" | "telegram" | "whatsapp" | "instagram" | "phone" | "email" | "link"; raw: string; href?: string | null; label?: string | null }
/**
 * The public profile. On save every field is optional: a field left out keeps its value, null or
 * empty clears it. `about` is checked against the community guidelines before it is saved.
 */
export interface PublicProfileFields { filter_profile?: import("../people-filters").PeopleFilterProfile | null; name: string | null; city: string | null; city_point: [number, number] | null; username?: string | null; about?: string | null; links?: PublicLink[]; /** About me story: the public items in order (each answer checked before it is saved). */ story?: import("../about-story").WireStoryItem[] }
export interface DiscoverySettings { listed: boolean; message_requests: boolean }
export interface MessageRequestsBackend {
  /** `personId`: "acct:<id>". Sending again returns the same request. */
  send(personId: string, text: string, pictureReply?: PictureReply): Promise<{ id: string; state: string }>;
  /** Opens the 1:1 chat (its first message is the request); returns the chat id. */
  accept(id: string): Promise<string>;
  /** Silent: the sender keeps seeing "Request sent". */
  decline(id: string): Promise<void>;
  restore(id: string): Promise<void>;
  declined(): Promise<import("../social").MessageRequest[]>;
}
export interface CommunityDraft {
  id: string;
  title: string;
  description: string;
  join_mode: "open" | "approval";
  space_ids: string[];
  space_id?: string;
}

export interface SpaceCommunity {
  id: string;
  title: string;
  description: string;
  official: boolean;
  approved?: boolean;
}

export type CommunityReviewTier = "off" | "on_device_only" | "cloud_review";
export type CommunityReviewScope = "images" | "images_and_text";
export interface CommunityReviewPolicy {
  tier: CommunityReviewTier;
  scope: CommunityReviewScope | null;
  rules: string;
  version: number;
  acknowledged: boolean;
  cloud_available: boolean;
}

export type CommunityReviewUpdate = Pick<CommunityReviewPolicy, "tier" | "scope" | "rules" | "version">;

export interface CommunityView {
  id: string;
  title: string;
  description: string;
  members: number;
  capacity: number;
  full: boolean;
  join_mode: CommunityDraft["join_mode"];
  questions: string[];
  history_policy: "full" | "from_join" | "none";
  membership?: { state: string; role: string; hidden: boolean };
  request?: { state: string };
  admin?: boolean;
  moderation?: CommunityReviewPolicy;
}

export interface CommunityRequest {
  id: string;
  account: { username: string };
  answers: string[];
}

export interface CommunityBackend {
  create(draft: CommunityDraft, photo?: GroupPhoto): Promise<{ id: string; channelId: string }>;
  atSpace(space: string): Promise<SpaceCommunity[]>;
  manageSpace(space: string): Promise<SpaceCommunity[]>;
  approveLink(space: string, id: string): Promise<void>;
  removeLink(space: string, id: string): Promise<void>;
  createChannel(id: string, name: string): Promise<string>;
  get(id: string): Promise<CommunityView>;
  mine(): Promise<{ id: string; title: string }[]>;
  requests(id: string): Promise<CommunityRequest[]>;
  decide(id: string, request: string, approve: boolean): Promise<void>;
  join(id: string, answers: string[], cloudReviewVersion?: number): Promise<void>;
  setModeration(id: string, policy: CommunityReviewUpdate): Promise<void>;
  acknowledgeModeration(id: string, version: number): Promise<void>;
  setHidden(id: string, hidden: boolean): Promise<void>;
  settings(id: string, join_mode: CommunityView["join_mode"], questions: string[], history_policy: CommunityView["history_policy"]): Promise<void>;
}

/** Check-ins (docs/specs/check-ins.md): "I'm here" at events (server) and saved spaces (sealed peer
 * cards only). Accounts only. */
export interface CheckinsBackend {
  own(): Promise<{ event: import("../checkins").EventCheckin | null; space: import("../checkins").SpaceCheckin | null }>;
  /** The event to check in to: already the parent of a sub-event. */
  checkInEvent(event: EventItem): Promise<import("../checkins").EventCheckin>;
  checkOutEvent(eventId: string): Promise<void>;
  /** Who else is here (only while checked in here): public profiles, `met` marks connections. */
  here(eventId: string): Promise<{ people: import("../checkins").HerePerson[]; count: number }>;
  checkInSpace(space: SpaceItem, audience: import("../checkins").CheckinAudience, notify: boolean): Promise<import("../checkins").SpaceCheckin>;
  checkOutSpace(): Promise<void>;
  settings(): Promise<import("../checkins").CheckinSettings>;
  setSettings(change: Partial<import("../checkins").CheckinSettings>): Promise<import("../checkins").CheckinSettings>;
  /** Switching accounts: only the active account can be checked in. */
  endAll(): Promise<void>;
}

export interface Backend {
  /** Reads the original on this device. The result is a positive-only media declaration. */
  readAiProvenance?(file: Blob, signal?: AbortSignal): Promise<import("./media-provenance").AiProvenance | undefined>;
  messageSchedules?: (chat: string) => import("../scheduled-messages").MessageSchedules;
  mode: BackendMode;
  /** Paid plans (docs/specs/subscriptions.md "Payments"): status and catalog; Checkout and the
   * Stripe portal are redirects (web only). */
  billing?: {
    status(): Promise<import("../billing").BillingStatus | null>;
    checkout(plan: import("../billing").PaidPlan, interval: import("../billing").BillingInterval): Promise<{ url: string; kind: "checkout" | "change" }>;
    portal(): Promise<{ url: string }>;
    /** Back from Checkout: Stripe's session id from the return URL. */
    finish(session: string): Promise<import("../billing").BillingStatus>;
    /** The launch promo's welcome note was shown (once, on any device). */
    welcomeSeen(): Promise<void>;
  };
  /** The public People directory (accounts; guests and visitors use the public endpoint). */
  directory?: {
    page(near: string | undefined, offset: number): Promise<import("../public-directory").DirectoryPage>;
    /** One listed person's public profile, with their public "about me" and public links. */
    person?(id: string): Promise<import("../public-directory").DirectoryEntry>;
  };
  publicProfile?: { get(): Promise<PublicProfileFields>; set(fields: Partial<PublicProfileFields>): Promise<PublicProfileFields> };
  discovery?: { get(): Promise<DiscoverySettings>; set(settings: Partial<DiscoverySettings>): Promise<DiscoverySettings> };
  messageRequests?: MessageRequestsBackend;
  /** Server-side block (message requests and the directory), besides the synced list. */
  block?: (personId: string) => Promise<void>;
  unblock?: (personId: string) => Promise<void>;
  /** Disappearing messages for a whole chat (docs/specs/disappearing-messages.md): 0 = off. */
  setDisappearing?: (chatId: string, seconds: number) => Promise<void>;
  /** Private account settings, end-to-end encrypted and synced (accounts only). */
  preferences?: {
    get(): Promise<Record<string, unknown> | null>;
    set(key: string, value: unknown): Promise<void>;
  };
  /** Own birthday settings, end-to-end encrypted and shared by audience (accounts, docs/specs/birthdays.md). */
  birthdays?: {
    get(): Promise<import("../birthdays").OwnBirthday>;
    set(change: Partial<import("../birthdays").OwnBirthday>): Promise<import("../birthdays").OwnBirthday>;
  };
  reminders?: RemindersBackend;
  /** Cross-posting public posts through the account's Buffer (accounts on the real backend). */
  crosspost?: import("../crosspost").CrosspostBackend;
  contacts: ContactsBackend;
  posts: PostsBackend;
  chats?: ChatBackend;
  communities?: CommunityBackend;
  /** Where you are shown to people you've met (names only, end-to-end encrypted; own-location.ts). */
  location?: {
    set(location: SharedLocation | null): Promise<void>;
  };
  connectionCodes?: {
    /** `username`: the account username for the QR text; none for a guest (no username). */
    create(): Promise<{ token: string; refresh_in_ms: number; profile_key?: string | null; username?: string }>;
    /**
     * The code made on this device, with no network (docs/specs/offline-qr.md): instant and
     * offline. `null` until the device registered its QR key (the first `create` online).
     */
    /**
     * Codes made at once from the QR material in memory (a separate worker), never waiting behind
     * the core's network calls; `null` until the material arrived.
     */
    instant?(): Promise<{
      token: string; refresh_in_ms: number; profile_key?: string | null;
      upcoming: { token: string; starts_at_ms: number; ends_at_ms: number }[];
    } | null>;
    /** Reload the QR material in the background (a new profile key, a registered key). */
    refreshMaterial?(): void;
    local(): Promise<{
      token: string; refresh_in_ms: number; profile_key?: string | null;
      /** This and the next codes with the local times they are shown (ms since 1970). */
      upcoming: { token: string; starts_at_ms: number; ends_at_ms: number }[];
    } | null>;
    preview(code: import("../connection-qr").ConnectionCode): Promise<{ ticket: string; peer: CorePerson; draft: ContactDraft; hasSharedProfile: boolean }>;
    saveScannedContact(draft: ContactDraft, hasSharedProfile: boolean): Promise<SavedContact>;
    redeem(ticket: string, token: string, peer: CorePerson): Promise<void>;
    sharePlace(peer: string, place: CorePlace): Promise<void>;
    scan(token: string): Promise<{ id: string; name: string; pending: boolean }>;
    requests(): Promise<{ id: string; name: string }[]>;
    accept(id: string): Promise<void>;
    decline(id: string): Promise<void>;
    cancel?(id: string): Promise<void>;
    remind?(id: string): Promise<void>;
  };
  /**
   * After scanning a connection QR: fetch the owner's private profile and decrypt it with the key
   * from the code (end-to-end; the server only stores ciphertext). Returns a contact draft prefill.
   */
  privateProfile?: (token: string, key: string) => Promise<{ personId: string; name: string; draft: Partial<ContactDraft> }>;
  /** What you share with people who scan your QR (encrypted; the key is in your QR). */
  sharedProfile?: {
    get(): Promise<SharedProfile>;
    set(shared: SharedProfile): Promise<SharedProfile>;
    setFilterProfile<K extends import("../people-filters").ProfileField>(
      field: K, value: import("../people-filters").FilterProfileValues[K] | null,
    ): Promise<void>;
    /**
     * The private name only (how you introduce yourself; empty clears it). Part of the same
     * encrypted profile; connections see it instead of your username.
     */
    setName(name: string): Promise<SharedProfile>;
  };
  /**
   * Your home address and who sees it (core `home_address` / `home_address_set`): an encrypted
   * record of its own, sent in peer cards only to the connections allowed. Accounts only.
   */
  homeAddress?: {
    get(): Promise<HomeAddressView>;
    set(address: CorePlace | null, visibility: import("../types").HomeVisibility): Promise<HomeAddressView>;
  };
  /** Silent rejects, contact invites and email notifications (docs/specs/invite-links.md). */
  invites?: InvitesBackend;
  /** Your profile link and chats started through one (docs/specs/profile-links.md). */
  profileLinks?: ProfileLinksBackend;
  /** Guests: open the name and consent sheet if needed, then create the device identity. */
  ensureIdentity?: (reason: import("../local-profile").ProfileReason, detail?: import("../local-profile").ProfileDetail) => Promise<void>;
  /** Files in chats are for accounts only. */
  canAttachFiles?: () => boolean;
  /** Creating group chats is for accounts only; guests join groups they are added to. */
  canCreateGroups?: () => boolean;
  /** What this person's plan allows, guests included. */
  planLimits?: () => Promise<import("../plan-limits").PlanLimits>;
  /** Global availability of a username for signup, with free alternatives. */
  checkUsername?: (name: string) => Promise<{ valid: boolean; available: boolean; suggestions: string[] }>;
  /** Removal requests (DSA Art. 16): anyone, no account needed. */
  removalRequest: (request: RemovalRequest) => Promise<RemovalReceipt>;
  /** Short share links (`/s/<code>`, lib/short-link.ts): `create` needs an account; `resolve` is public. */
  shortLinks?: {
    create(kind: import("../short-link").ShortLinkKind, id: string): Promise<string>;
    resolve(code: string): Promise<import("../short-link").ShortLinkTarget | null>;
  };
  /** Events (docs/specs/events-projects.md): the list lives in `demo.events`. */
  events?: EventsBackend;
  checkins?: CheckinsBackend;
  /** Projects: a person's projects (profile tab) and one's own composer. */
  projects?: ProjectsBackend;
  spaces?: {
    refresh(): Promise<void>;
    create(space: SpaceDraft): Promise<SpaceItem>;
    update(id: string, space: SpaceDraft): Promise<SpaceItem>;
    save(id: string, saved: boolean): Promise<void>;
  };
  canSearchPeople?: () => boolean;
  searchPeople?: (query: string) => Promise<import("../types").Person[]>;
  follow?: (id: string, following: boolean) => Promise<void>;
  disconnect?: (id: string) => Promise<void>;
  requestConnection?: (id: string) => Promise<void>;
  refreshPeople?: () => Promise<void>;
  setClose?: (id: string, close: boolean) => Promise<void>;
  /**
   * Profile images (signed-up accounts only; guests have none). Both are checked once by the
   * server before they are saved; errors carry the server's code (`422: image_no_face`, …).
   */
  profileImages?: ProfileImagesBackend;
  /** Profile picture likes and history (docs/specs/profile-picture-history.md). */
  profilePictures?: ProfilePicturesBackend;
  /** Profile backgrounds (accounts only), the same checked pipeline as profile images. */
  profileBackgrounds?: ProfileBackgroundsBackend;
  /**
   * Your interests (docs/specs/interests.md): public ones on your public profile, private ones in
   * the end-to-end encrypted private profile. Custom tags are checked before they're added.
   */
  interests?: InterestsBackend;
  /**
   * The own details People filters by, read again into `demo.me` (public fields, interests and the
   * encrypted private profile). PeopleFilterSetup waits for it: saving replaces what is stored.
   */
  filterDetails?: { load(): Promise<void> };
  /** GDPR export and deletion through the core (real build; the demo has device data only). */
  privacy?: PrivacyBackend;
  /** Settings → Security: devices, re-authentication, password and recovery key (docs/specs/account-security.md). */
  security?: SecurityBackend;
  /** Settings → Account: username, email and requests about one's data. */
  account?: AccountBackend;
  /** Device-owned chat history: backups, restores and new-device transfers (docs/specs/chat-history.md). */
  history?: HistoryBackend;
  /** The app-lock PIN check value (real build: the core's Argon2id; demo: WebCrypto). */
  appLockPin?: AppLockPinBackend;
  /** Toast wording: "in this browser" / "from this browser" (fixtures), "to/from your account" (real). */
  savedWhere: string;
  deletedWhere: string;
}

export interface InterestsBackend {
  /** Public interests need an account (guests share private ones only). */
  publicAllowed(): boolean;
  /** The community-guidelines check of a custom tag, before it is added or made public. */
  check(tag: string, visibility: "public" | "private"): Promise<import("../components/InterestPicker").TagCheck>;
  /** Save the whole list (public to the public profile, private into the encrypted private profile). */
  save(list: import("../interests").OwnInterest[]): Promise<void>;
}
/** What the event and project composers save (media: newly prepared files, or `{keep: i}` for an attachment the item already has). */
export type ItemMedia = PreparedPostMedia | { keep: number };
export interface ItemSave<B> {
  body: B;
  audience: import("../types").ItemAudience;
  /** Connection ids (audience `invited`). */
  invitees?: string[];
  media: ItemMedia[];
  /** Edit this item (a new revision) instead of creating one. */
  id?: string;
}
/** In-app notice about an event: you were invited, it changed, or it was cancelled. */
export interface ItemNotice { id: string; postId: string; kind: "invited" | "changed" | "cancelled" | "signup" | "accepted" | "declined" | "rush"; title: string | null; createdAt: string; seen: boolean;
  /** `rush`: how many people wait for the host. */
  count?: number }
type WhoCanJoin = import("../types").WhoCanJoin;
/** The host's view: who can join, how many people wait, and until when new guests wait because of a rush. */
export interface EventJoining { who: WhoCanJoin; waiting: number; rushUntil: string | null }
/** One person on the host's list: going or interested, a sign-up's approval and its answers (opened on the host's device). */
export interface EventAttendee { id: string; name: string; status: "going" | "interested"; approval?: "none" | import("../types").SignupApproval; answers?: Record<string, string>; answersUnreadable?: boolean;
  /** Someone without an account, and when they asked. */
  guest?: boolean; at?: string }
export interface EventsBackend {
  /** Upcoming events into `demo.events`; `interests` narrows public events to these interest ids. */
  refresh(interests?: string[]): Promise<void>;
  atSpace?(id: string): Promise<import("../types").EventItem[]>;
  save(save: ItemSave<import("../types").EventBody>, progress?: (progress: PublishProgress) => void): Promise<PublishResult>;
  remove(id: string): Promise<void>;
  /** Join or leave a community listing: private to the account, synced, unknown to the server. */
  join?(id: string, joined: boolean): Promise<void>;
  /** `null`: leave (remove the answer). */
  rsvp(id: string, status: import("../types").RsvpStatus | null): Promise<void>;
  /**
   * Interested, or not any more: private to the account and the audience it chose (the server is
   * not told); it replaces "going". A listing is only an entry in the encrypted preferences.
   */
  interest?(id: string, interested: boolean, listing: boolean): Promise<void>;
  /** Who sees which events the account is going to or interested in. */
  audience?: {
    get(): Promise<import("../event-people").EventAudience>;
    set(audience: import("../event-people").EventAudience): Promise<import("../event-people").EventAudience>;
  };
  /** Sign up ("going") with the event's sign-up form; the answers are sealed to the host. */
  signup(id: string, answers: Record<string, string>): Promise<void>;
  /** The host's attendee list (going, sign-ups waiting for approval or declined, and interested). */
  attendees(id: string): Promise<EventAttendee[]>;
  /** The host accepts or declines a sign-up. */
  decide(id: string, person: string, decision: "accepted" | "declined"): Promise<void>;
  /** Accept or decline all requests the host sees (`people`), and change who can join in the same step. */
  decideAll?(id: string, people: string[], decision: "accepted" | "declined", who?: WhoCanJoin): Promise<EventJoining>;
  joining?: { get(id: string): Promise<EventJoining>; set(id: string, who: WhoCanJoin): Promise<EventJoining> };
  /** The calendar file of one event. */
  ics(id: string): Promise<{ ics: string; filename: string }>;
  notices(): Promise<ItemNotice[]>;
  seen(ids: string[]): Promise<void>;
  /**
   * "Is it one of these?" when publishing for everyone: at most five upcoming public events of
   * other people like the new one (lib/similar-events.ts). Accounts ask the server, the demo
   * matches its own events.
   */
  similar?(query: import("../similar-events").SimilarQuery): Promise<import("../types").EventItem[]>;
  /** A conference's programme from the server (parent event id): the sessions, cancelled ones included. */
  schedule?(id: string): Promise<{ conference: import("../types").ConferenceSummary; sessions: import("../types").EventItem[] }>;
  /** Upcoming events matching the words (2+ characters), conference sessions included. */
  search?(query: string): Promise<import("../types").EventItem[]>;
  /** One event by id (a session opened from a link or a reminder). */
  get?(id: string): Promise<import("../types").EventItem | null>;
  /** "lu.ma" for "https://www.lu.ma/…" (computed locally; the link is never opened). */
  linkHost(url: string): string | null;
  report?: (id: string, reason: ReportReason, note: string) => Promise<void>;
}
export interface ProjectsBackend {
  /** A person's projects as this account may see them ("me" for one's own). */
  of(personId: string): Promise<import("../types").Project[]>;
  /** One project this account may see, by id (null when it isn't available). */
  get?: (id: string) => Promise<import("../types").Project | null>;
  save(save: ItemSave<import("../types").ProjectBody>, progress?: (progress: PublishProgress) => void): Promise<PublishResult>;
  remove(id: string): Promise<void>;
  report?: (id: string, reason: ReportReason, note: string) => Promise<void>;
}

export type ProfileImageKind = "public" | "private";
export interface ProfileBackgroundsBackend {
  /** True for a signed-up account (guests can't have backgrounds). */
  available(): boolean;
  /** The own background of that kind on this device (object URLs), if any. */
  current(kind: import("../profile-backgrounds").BackgroundKind): import("../profile-backgrounds").ProfileBackground | null;
  /**
   * Check and save a picture cropped and prepared on this device (`prepareProfileBackgroundCrop`:
   * card and header sizes of the header crop; `crop` centred for such pictures).
   */
  set(kind: import("../profile-backgrounds").BackgroundKind, picture: { card: Blob; header: Blob; aiProvenance?: import("./media-provenance").AiProvenance }, crop: import("../profile-backgrounds").BackgroundCrop): Promise<{ ai: boolean }>;
  /** Delete it (the server deletes the stored blobs at once). */
  remove(kind: import("../profile-backgrounds").BackgroundKind): Promise<void>;
  /** Fetch the sharp header size of a person's background once their profile opens. */
  loadHeader?(personId: string): void;
}

/** Who may see a past profile picture: only you, people you've met, everyone. */
export type PictureVisibility = "owner" | "met" | "everyone";
/** One profile picture a viewer may see (docs/specs/profile-picture-history.md). */
export interface ProfilePicture {
  id: string;
  kind: "public" | "private";
  current: boolean;
  /** When it became the profile picture, and (past pictures) when it was replaced (ms). */
  setAt: number;
  retiredAt?: number;
  likes: number;
  liked: boolean;
  /** Your own pictures only. Current ones: public "everyone", private "met". */
  visibility?: PictureVisibility;
  ai: boolean;
  /** 3 (or 2) for current pictures; 1 for past ones (only the large size is kept). */
  sizes: number;
}
export interface PictureLiker { personId: string; name: string; handle?: string; at: number }
/** A chat message's reference to a profile picture (a reply; never the picture itself). */
export interface PictureReply { owner: string; picture: string }
export interface ProfilePicturesBackend {
  /** `personId`: "me" or a person id. */
  list(personId: string): Promise<ProfilePicture[]>;
  /** The picture as a URL (past ones: their large size, scaled by the place showing it). */
  image(personId: string, picture: ProfilePicture, size: "small" | "medium" | "large"): Promise<string | null>;
  like(id: string, liked: boolean): Promise<void>;
  /** Who liked one of your pictures, newest first. */
  likes(id: string): Promise<PictureLiker[]>;
  setVisibility(id: string, visibility: PictureVisibility): Promise<void>;
  remove(id: string): Promise<void>;
}
export interface ProfileImagesBackend {
  /** True for a signed-up account (guests can't have profile images). */
  available(): boolean;
  /**
   * The own image of that kind on this device (the small size as an object URL), if any.
   * `sizes`: 3, or 2 for a picture saved before the three sizes (docs/specs/profile-images.md "Sizes").
   */
  current(kind: ProfileImageKind): { url: string; ai: boolean; sizes: number } | null;
  /** Check and save a picture cropped and prepared on this device (`prepareProfilePictureCrop`: small, medium, large squares). */
  /**
   * `verification` (private pictures of a verified person): `kept`/`moved` the badge stays (same
   * file, or this device confirmed the same person), `removed` it was removed, `none` there was none.
   */
  /** `samePicture`: Reposition (no past picture; likes kept). */
  set(kind: ProfileImageKind, image: { small: Blob; medium: Blob; large: Blob; aiProvenance?: import("./media-provenance").AiProvenance }, options?: { samePicture?: boolean }): Promise<{ ai: boolean; verification?: PictureVerification }>;
  remove(kind: ProfileImageKind): Promise<void>;
  confirmation?(person: string): Promise<PhotoConfirmation | null>;
  /** Answer a routine photo question: yes, no or "Not sure" (no vote). */
  confirmPhoto?(person: string, check: string, answer: import("../photo-questions").PhotoAnswer): Promise<void>;
  /** The routine photo questions the server offered this account (no context: the device adds it). */
  photoQuestions?(): Promise<import("../photo-questions").OfferedQuestion[]>;
  /**
   * A larger size of a shown picture as an object URL, loaded once and cached: `person` is "me"
   * or a person id, `shown` the small URL that person's avatar shows now (it picks the own
   * picture's kind and drops stale requests). Null when it can't be loaded.
   */
  sized(person: string, shown: string, size: "medium" | "large"): Promise<string | null>;
}
export interface PhotoConfirmation {
  state: "pending" | "verified" | "not_confirmed";
  prompt: string | null;
  local_check: "unverified" | "attested";
}
/** How an identity confirms its deletion (`delete_options`). */
export interface DeleteOptions {
  kind: "guest" | "account";
  methods: ("confirm" | "passkey" | "authenticator" | "email")[];
  email?: string | null;
}
export type DeleteReauth =
  | { method: "passkey" }
  | { method: "authenticator"; code: string }
  | { method: "email"; verification_id: string; code: string };
export interface PrivacyBackend {
  /** `null` when there is no server identity on this device (a guest who never went online). */
  hasServerIdentity(): boolean;
  /** The same, asked of the core now: export and deletion must never skip the server because the
   * remembered state is missing or old. Throws when the core can't answer (open in another tab). */
  checkServerIdentity(): Promise<boolean>;
  server: import("../privacy/export").ServerSource;
  deleteOptions(): Promise<DeleteOptions>;
  sendDeleteCode(): Promise<{ verification_id: string }>;
  /** Delete on the server (when there is a server identity), then stop the core; the caller wipes the device. */
  deleteAccount(reauth: DeleteReauth | null): Promise<void>;
}

export type DataRequestKind = "object" | "pause" | "correct" | "question";
/** Settings → Account (docs/specs/account-changes.md, data-requests-in-app.md). */
export interface AccountBackend {
  email(): Promise<string | null>;
  checkUsername(name: string): Promise<{ valid: boolean; available: boolean; suggestions: string[] }>;
  /** Once every 30 days; the old name stays locked for 90. */
  changeUsername(username: string): Promise<void>;
  /** Both may fail with `reauthentication_required`: confirm it's the person, then again. */
  sendEmailCode(email: string): Promise<{ verification_id: string }>;
  changeEmail(email: string, verificationId: string, code: string): Promise<void>;
  /** `email` only for guests: an account is answered at its own address. */
  ask(request: { kind: DataRequestKind; message: string; email?: string }): Promise<{ id: string }>;
}

/** A device signed in to the account (`security_devices`). Times are ISO 8601. */
export interface SecurityDevice {
  id: string;
  label: string;
  platform: string;
  created_at: string;
  last_seen_at: string;
  current: boolean;
}
export interface ReauthOptions {
  methods: ("passkey" | "authenticator" | "email")[];
  email?: string | null;
}
export type ReauthProof = DeleteReauth;
/** Settings → Security (docs/specs/account-security.md). Every change may fail with `reauthentication_required`. */
export interface SecurityPasskey {
  id: string;
  name: string | null;
}

export interface SecurityBackend {
  /** `account`: the server lists devices; `demo`: two sample devices in this page; `guest`: none. */
  mode(): "account" | "demo" | "guest";
  devices(): Promise<SecurityDevice[]>;
  signOut(id: string): Promise<void>;
  /** Without a paid plan: go on with one device (this one without an id), the others are paused. */
  useOnly(id?: string): Promise<void>;
  signOutOthers(): Promise<number>;
  reauthOptions(): Promise<ReauthOptions>;
  sendReauthCode(): Promise<{ verification_id: string }>;
  reauth(proof: ReauthProof): Promise<void>;
  changePassword(password: string): Promise<void>;
  recoveryKey(): Promise<boolean>;
  createRecoveryKey(): Promise<string>;
  removeRecoveryKey(): Promise<void>;
  addPasskey(): Promise<void>;
  passkeys(): Promise<SecurityPasskey[]>;
  renamePasskey(id: string, name: string): Promise<void>;
  removePasskey(id: string): Promise<void>;
  backupCodeCount(): Promise<number>;
  replaceBackupCodes(): Promise<string[]>;
  /** Account protection (docs/specs/login.md): the second step, passkeys, recovery key. */
  protection(): Promise<AccountProtection>;
  /** `off` needs a recent re-authentication and the password (checked on this device). */
  setSecondFactor(method: SecondFactor, password?: string): Promise<void>;
  startAuthenticator(): Promise<{ secret: string; uri: string }>;
  confirmAuthenticator(code: string): Promise<void>;
}
/** The second step for password logins on a new device. */
export type SecondFactor = "email" | "authenticator" | "off";
export interface AccountProtection {
  secondFactor: SecondFactor;
  authenticatorEnrolled: boolean;
  passkeys: number;
  recoveryKey: boolean;
  /** ISO 8601; the protect-your-account card waits 7 days unless there is a connection. */
  createdAt: string | null;
  hasConnections: boolean;
  email: string | null;
}
export interface AppLockPinBackend {
  hash(pin: string): Promise<{ salt: string; hash: string }>;
  verify(pin: string, stored: { salt: string; hash: string }): Promise<boolean>;
  /** Seconds to wait after `failures` wrong PINs. */
  delay(failures: number): Promise<number>;
  /** "Log out" on the lock screen (real build: sign out and clear this browser). */
  logOut?(): Promise<void>;
}

export type PictureVerification = "kept" | "moved" | "removed" | "none";


/** Profile links (docs/specs/profile-links.md). */
export interface ProfileLinksBackend {
  /** Accounts have a profile link; guests share their in-person code only. */
  available(): boolean;
  /** Your link (made on first use). `reset` gives a new code: old links stop working at once. */
  own(reset?: boolean): Promise<string>;
  /**
   * Start (or reopen) the chat with a link's owner and return its id. Without an identity the
   * device gets a guest identity first (the name sheet has already asked for name and consent).
   */
  chat(personId: string, link: import("../profile-link").ProfileLink): Promise<string>;
  /**
   * In a chat that came through your link, "We've met in person": the normal met request. They
   * are connected (and see private profiles) only once the other person accepts it.
   */
  met(personId: string): Promise<void>;
}

/** Request handling and contact invites (docs/specs/invite-links.md). */
export interface InvitesBackend {
  contactLink?(id: string): Promise<string>;
  revokeContact?(id: string): Promise<void>;
  inspectContact?(link: import("../invite-link").InviteLink): Promise<{ name?: string; photo?: string }>;
  redeemContact?(link: import("../invite-link").InviteLink): Promise<void>;
  /** Only accounts handle requests and email settings here. */
  available(): boolean;
  /** Silent reject: nothing is sent; the requester keeps seeing "pending". */
  reject(id: string): Promise<void>;
  /** Undo a silent reject: the request shows in People again. */
  restore(id: string): Promise<void>;
  rejected(): Promise<import("../social").PendingRequest[]>;
  email(): Promise<EmailSettings>;
  setEmail(connectionRequests: boolean): Promise<EmailSettings>;
}
export interface EmailSettings {
  connectionRequests: boolean;
  /** An Apple app is registered: pushes reach it, so no emails are sent. */
  nativeApp: boolean;
}

/** The account's backups (docs/specs/chat-history.md). Times are ms since 1970. */
export interface HistoryBackupStatus {
  /** The current cloud backup, or null. */
  cloud: { at: number; bytes: number; media?: { count: number; bytes: number } } | null;
  /** The cloud backup includes photos and files (opt-in; added from native apps). */
  withMedia?: boolean;
  /** Cloud cap with photos and files (messages and media together). */
  mediaLimit?: number;
  /** Cloud backup is switched on on this device. */
  cloudOn: boolean;
  /** When a backup file from this device was last saved. */
  localAt: number | null;
  /** This device has a recovery key. */
  hasKey: boolean;
  /** Cloud cap on stored ciphertext (messages only). */
  limit: number;
}
/** A request from a new device of this account, waiting for approval here. */
export interface HistoryTransferRequest { id: string; platform: string; code: string; createdAt: number }
/** This device's own request for history. */
export type OwnHistoryTransfer =
  | { status: "none" | "expired" }
  | { status: "requested" | "declined"; code: string }
  | { status: "complete"; messages: number };
export interface HistoryBackend {
  status(): Promise<HistoryBackupStatus>;
  /** The recovery key; `create` makes one when this device has none. It never leaves the device. */
  recoveryKey(create: boolean): Promise<{ key: string; created: boolean }>;
  /** An encrypted backup file of this device's messages (works offline). */
  backupFile(): Promise<Blob>;
  /** The user saved the last backup file. */
  backupSaved(): Promise<HistoryBackupStatus>;
  /** Upload a fresh cloud backup; it replaces the old one only once complete. */
  cloudUpload(withMedia?: boolean): Promise<HistoryBackupStatus>;
  /** Turn cloud backup off; the server deletes it. */
  cloudOff(): Promise<HistoryBackupStatus>;
  /** Restore with the user's recovery key; resolves to the number of messages added. */
  restoreFile(file: Blob, key: string): Promise<number>;
  restoreCloud(key: string): Promise<number>;
  /** New devices asking for this device's history. */
  transferRequests(): Promise<HistoryTransferRequest[]>;
  approveTransfer(id: string): Promise<void>;
  declineTransfer(id: string): Promise<void>;
  /** On the new device: ask, then poll `transferStatus` (it imports once approved). */
  requestTransfer(): Promise<OwnHistoryTransfer>;
  transferStatus(): Promise<OwnHistoryTransfer>;
  cancelTransfer(): Promise<void>;
}

export type SpaceDraft = {
  id?: string;
  title: string;
  address: string;
  city: string;
  category: string;
  description: string;
  hours: string;
  interests: string[];
  lat_e6?: number;
  lon_e6?: number;
  meeting_places?: { address: string; city?: string }[];
};
