export interface Person { filterProfile?: import("./people-filters").PeopleFilterProfile; privateFilterProfile?: import("./people-filters").PeopleFilterProfile; meetingKind?: "inPerson" | "online";  /** A guest (no account; docs/specs/account-free.md): the guest card instead of a profile. */ guest?: boolean; /** People directory (docs/specs/message-requests.md): km between the viewer's city and this person's public city, from the server. */ distanceKm?: number | null; /** Listed in the public People directory. */ publicDirectory?: boolean; /** Accepts message requests from people who haven't met them (directory people; unset: unknown). */ messageRequests?: boolean; /** Demo filler (sample population, guest preview samples): never a real connection. See demo-filler.ts. */ dummy?: boolean; /** Real accounts: ids of your connections this person is also connected with (computed on your device from their peer card). */ mutualIds?: string[]; id: string; name: string; handle: string; location: string; tagline: string; about: string; avatar: string; /** Real accounts: the shown picture is their public profile image and it is labelled AI generated. */ avatarAi?: boolean; /** Real accounts, own profile: the public profile image ("" none) and its AI label, for the public view. */ publicAvatar?: string; publicAvatarAi?: boolean; cover: string; /** Public "about me" (everyone; moderated) and the messenger links marked public. */ publicAbout?: string; publicLinks?: import("./backend/types").PublicLink[]; /** A connection's "about me" from their end-to-end encrypted private profile (yours: your own). */ privateAbout?: string; /** A connection's home city from their private profile. */ privateHomeCity?: string; /** About me story (lib/about-story.ts): the public items (everyone) and, for connections and yourself, the private ones. */ publicStory?: import("./about-story").WireStoryItem[]; privateStory?: import("./about-story").WireStoryItem[]; /** Real accounts: the background this viewer sees (the private one for connections, else the public one), null for none; unset for demo people (their cover is used). */ background?: import("./profile-backgrounds").ProfileBackground | null; /** Own profile: the public background, for the public view. */ publicBackground?: import("./profile-backgrounds").ProfileBackground | null; /** Profile verification shown with the private photo (connected people and yourself): until when it counts. */ verified?: { at: number; expires: number }; connected: boolean; following: boolean; mutual: number; /** Public interests: curated ids or `custom:<tag>` (lib/interests.ts). */ interests: string[]; /** Private interests (end-to-end encrypted private profile): yours, or a connection's. */ privateInterests?: string[]; currentCity?:string|null; homeCity?:string; country?:string; closeFriend?:boolean; privateName?: string; contacts?: {phone?:string;signal?:string;instagram?:string;email?:string;bluesky?:string}; /** Optional profile home address: reaches only the people its owner allows (never public, never in share links). */ homeAddress?: HomeAddress; /** Who the owner shares their home address with: close friends only (default) or everyone they've met. */ homeAddressVisibility?: HomeVisibility; /** Where you met (connected people only). */ meetingPlace?: MeetingPlace; /** Real accounts: when you connected (the core's `connections` row `connected_at`, ISO). */ connectedAt?: string; /** Rough last seen (docs/specs/last-seen.md), people met in person only; never a time. */ lastSeen?: import("./last-seen").LastSeen; }
export interface Comment { id: string; author: string; text: string;
  /** The commenter's person id (real accounts; demo comments by you). */ authorId?: string;
  /** Whether the commenter has met the post's author (computed on the device). Links from people
   * who have not are shown as plain text. Absent: the demo's own sample network (met). */ metAuthor?: boolean;
  /** Your own comment on a public post while it is checked, or after the check stopped it. */ status?: 'pending' | 'blocked' | 'held';
  /** Why your comment was not published (statement of reasons). */ statement?: ModerationStatement;
  editedAt?: string;
  /** When it was written (accounts; the demo's older samples have none). */ createdAt?: string; }
/**
 * A statement of reasons (docs/specs/posting.md "Strikes"): what was decided, why, that it was
 * automatic, and how to appeal. Shown only to the person it is about.
 */
export interface ModerationStatement {
  decision: 'removed' | 'not_published' | 'held' | 'strike' | 'public_pause' | 'suspended' | string;
  category: string;
  reason: string;
  /** `/legal/guidelines#<category>`. */
  guideline: string;
  automated: boolean;
  automated_note?: string;
  appeal?: { route?: string; how: string };
}
/**
 * Where a post was shared from, at the precision the author chose. City/country store the
 * place's centre, never the author's real position; only "exact" stores a spot. In the
 * real backend this sits inside the end-to-end encrypted post payload (post audience only).
 */
export interface CrosspostLink { service: string; url: string }
export interface PostLocation { precision: 'city' | 'country' | 'exact'; label: string; latitude: number; longitude: number; }
export interface PostEditVersion {
  revision: number;
  createdAt: string;
  text: string;
  place?: string;
}
export interface PostPollDefinition { questions: { prompt: string; options: string[] }[] }
export interface PostPollResults { totals: number[][]; answers: number[] | null }
export interface Post { poll?: PostPollDefinition; localPollAnswers?: number[]; /** Demo filler (demo-filler.ts): display only, never sent anywhere. */ dummy?: boolean; id: string; authorId: string; text: string; time: string; createdAt?: string; localDemo?: boolean; audience: 'met' | 'public' | 'close'; image?: string; imageAlt?: string; video?:string; mediaLayout?:'landscape'|'portrait'; ai?: boolean;
  /** Media positions (0-based, in attachment order) labelled AI generated; absent = `ai` describes the first media. */
  aiMedia?: number[]; liked: boolean; likes: number; comments: Comment[]; location?: PostLocation;
  /** Own posts on the real backend: moderation state of a public post (absent = published). */
  status?: PostStatus;
  /** Why an own public post was not published or is waiting (shown only to its author). */
  moderationReason?: string;
  /** Own met or close-friends posts: share links are active (docs/specs/posting.md "Share links"). */
  sharedByLink?: boolean;
  /** Own public posts: the Buffer channels it was cross-posted to and how that went (author only). */
  crossposts?: import("./crosspost").Crosspost[];
  crosspostLinks?: CrosspostLink[];
  /** Edits (docs/specs/posting.md "Editing"): the revision (0 = original) and when it was edited. */
  revision?: number; editedAt?: string;
  previousVersions?: PostEditVersion[];
  profilePinnedAt?: string;
  /** "Paid partnership" label under the author row. */
  paidPartnership?: boolean;
  /** Own posts: the statement of reasons for a removal or hold, and the appeal against it. */
  statement?: ModerationStatement;
  /** `decided_at`: when a person decided the appeal (never who). */
  appeal?: { id?: string; status: string; decided_at?: string | null } | null; }
export type PostStatus = 'published' | 'pending_moderation' | 'held' | 'blocked' | 'restricted' | 'removed' | 'awaiting_paid_answer';
/** Who sees an event or project: everyone, people you've met, close friends, or (events) invited connections. */
export type ItemAudience = 'public' | 'met' | 'close' | 'invited';
export type RsvpStatus = 'going' | 'interested' | 'not_going';
/** RSVP state from the server: plain counts, your answer, and only your own connections who are going. */
export interface EventRsvp { going: number; interested: number; mine: RsvpStatus | null; connectionsGoing: { id: string; name: string }[];
  /** Sign-ups that need the host's approval: your sign-up's state; `pending` counts waiting sign-ups (host only). */
  approval?: SignupApproval | null; pending?: number; }
/** A sign-up the host approves: waiting, accepted or declined. */
export type SignupApproval = 'pending' | 'accepted' | 'declined';
/** Who sees a public event's address: everyone, or only people who signed up (others see an area). */
export type AddressVisibility = 'everyone' | 'attendees';
/** The circle shown instead of a hidden address: a randomly offset centre and its radius. */
export interface EventArea { lat_e6: number; lon_e6: number; radius_m: number }
/** One custom text question of an event's sign-up form. */
export interface SignupQuestion { id: string; text: string; required: boolean }
/** An event's sign-up rules: approval by the host and the sign-up form (docs/specs/events-projects.md "Address and sign-ups"). */
export interface EventSignup { approval?: boolean; questions?: SignupQuestion[] }
/** The body of an event as the core stores it (encrypted for private audiences). A place only
 * attendees see comes back as `{visibility: "attendees", hidden: true, area}` for everyone else. */
/** A conference summary on its parent event and on every session (docs/specs/conference-schedules.md). */
export interface ConferenceSummary {
  id: string; name: string; shortName: string; parentEventId: string; ticketRequired: boolean; timezone: string;
  startsOn: string; endsOn: string; sessionCount: number;
  source: { name: string; url: string; licence?: string; attribution: string };
}
/** What changed on an imported session when its feed moved it or its room. */
export interface ImportedChange { kind: "time" | "room" | "time_room" | "restored"; at: string; previous?: { starts_at?: string | null; ends_at?: string | null; room?: string | null } }
/** Marks an event that a feed keeps up to date (read-only here). */
export interface ImportedInfo { feedKind: "official" | "self_organised"; revision: number; change: ImportedChange | null; cancelled: boolean; pageUrl?: string }
export interface EventBody { parent_event_id?: string; ticket_required?: boolean; room?: string | null; track?: string; session_type?: string; speakers?: string[]; cancelled?: boolean; title: string; text: string; starts_at: string; ends_at: string; timezone: string; place?: { address: string; label?: string; space_id?: string; osm_id?: string; lat_e6?: number; lon_e6?: number; visibility?: AddressVisibility; hidden?: boolean; area?: EventArea }; online?: { url: string }; external?: { url: string }; interests?: string[]; signup?: EventSignup;
  /** Who can join, when saving (a setting beside the signed event): `whoCanJoin` of the item has the current one. */
  who_can_join?: WhoCanJoin; }
/** Everyone, guests too, or people with Plus and guests the host has met. */
export type WhoCanJoin = "everyone" | "plus";
/** A community listing's source; open-directory listings also name the licence and every
 * contributing source (docs/reports/community-spaces-europe.md). */
export interface ListingSource { name: string; url: string; licence?: string; sources?: { name: string; url: string; licence: string }[]; }
export interface SpacePhoto {
  id: string;
  space_id: string;
  source_url: string;
  author: string;
  licence: string;
  licence_url?: string | null;
  attribution: string;
}

export interface EventItem { /** Needs a ticket (any event; sessions inherit it from the conference). */ ticketRequired?: boolean; room?: string; cancelled?: boolean; imported?: ImportedInfo; conference?: ConferenceSummary; photos?: SpacePhoto[]; parentEventId?: string; live?: boolean; /** Demo filler (demo-filler.ts). */ dummy?: boolean; host?: string; hostId?: string; startsAt?: string; externalUrl?: string; listingSource?: ListingSource; id: string; title: string; venue: string; spaceId: string; date: string; time: string; image: string; description: string; category: string; attendees: string[]; going: boolean; /** Interested: private, shared with the chosen audience only (event-marks). */ interested?: boolean; address: string; x: number; y: number; latitude?: number; longitude?: number;
  /** Real or composed events (not the sample fixtures): the stored body, for detail and editing. */
  body?: EventBody; endsAt?: string; audience?: ItemAudience; invitees?: string[]; rsvp?: EventRsvp; own?: boolean; revision?: number; whoCanJoin?: WhoCanJoin;
  /** The address is shown only to people who signed up and this reader doesn't see it: the map shows `area` instead. */
  addressHidden?: boolean; area?: { latitude: number; longitude: number; radiusM: number };
  /** Cover media kind (the cover itself is in the post media store under the event id). */
  cover?: 'image' | 'video'; ai?: boolean; status?: PostStatus; moderationReason?: string; interests?: string[]; }
export interface CommunityPlace {
  id: string;
  address: string;
  city?: string;
  latitude?: number;
  longitude?: number;
}

export interface SpaceItem {
  /** `venue`: an event venue shown while its conference is on. */
  kind?: "community" | "venue";
  photos?: SpacePhoto[];
  own?: boolean;
  meetingPlaces?: CommunityPlace[];

  listingSource?: ListingSource;
  /** The official website of a community listing. */ website?: string;
  live?: boolean; /** Demo filler (demo-filler.ts). */ dummy?: boolean; host?: string; hostId?: string; city?: string; id: string; title: string; distance: string; rating: string; image: string; description: string; category: string; visitors: string[]; saved: boolean; address: string; /** Curated interest ids (lib/interests.ts). */ interests?: string[]; hours: string; x: number; y: number; latitude?: number; longitude?: number; }
/** A sticker, sent as its own message (no bubble): built-in (drawn from the app's packs by id)
 * or from the sender's own packs (`own`, its artwork travels with the message). */
export interface MessageSticker { id: string; pack: string; src: string; alt: string; own?: OwnMessageSticker }
/** An own-pack sticker in a message (docs/specs/stickers.md "Sending"). */
export interface OwnMessageSticker {
  format: "webp" | "png" | "apng" | "gif" | "tgs" | "webm";
  emoji?: string;
  still: boolean;
  anim: boolean;
  /** The pack's Telegram link, only when the sender shares it. */
  pack?: { title: string; link: string } | null;
  /** Demo: the library sticker that draws it (accounts: the message's own attachments). */
  libraryId?: string;
}
/** A group event shown as a centred line in the chat (docs/specs/group-chats.md). */
/** `joined`: someone joined through the invite link; `name` is the name they gave. */
/** In any chat also `timer` and `cleared`: someone cleared it for everyone up to `through` (docs/specs/chat-clear.md). */
export interface GroupEvent { type: "created" | "added" | "removed" | "left" | "renamed" | "photo" | "photo_removed" | "admin" | "joined" | "timer" | "cleared"; ids?: string[]; name?: string; admin?: boolean; via?: "link"; /** `timer`: the chat's disappearing-messages setting in seconds, 0 = off (docs/specs/disappearing-messages.md). */ seconds?: number; through?: number }
/**
 * A photo or video in a chat message (docs/specs/chat-media.md). The shape is known at once
 * (width/height, the tiny `blur` preview), so the bubble never jumps. Sizes come from `local`
 * object URLs (just sent from this device), `stored` demo photo ids, or the core (accounts).
 */
/**
 * A photo, video, voice message or any other file in a chat message (docs/specs/chat-media.md,
 * chat-files.md). Photos and videos have sizes (`width`, `height`, thumb/feed/poster); voice
 * messages a `waveform` (0…255 bars, computed on the sender's device) and `duration`; files their
 * `filename`, `mime` and `size`. Voice messages and files have the `full` part only.
 */
export interface ChatMedia {
  thumbnail?: boolean; pages?: number; summary?: string[];
  kind: "image" | "video" | "audio" | "file"; width: number; height: number; duration?: number; blur?: string; filename?: string; mime?: string;
  waveform?: number[]; size?: number;
  /** Voice messages: long pauses were shortened on the sender's device before sending. */
  pausesRemoved?: boolean;
  /** Voice messages: the sender's on-device transcript, sent encrypted with the audio (native apps). */
  transcript?: VoiceTranscript;
  local?: { thumb?: string; feed?: string; full: string; poster?: string };
  stored?: { thumb?: string; feed?: string; full: string; poster?: string };
}
/** Made on a device with the app (docs/specs/voice-transcription.md); `lang` is a BCP 47 tag. */
/** `rough`: made by the web's smaller in-browser model (docs/specs/voice-transcription.md "Web"). */
export interface VoiceTranscript { text: string; lang?: string; rough?: boolean }
/**
 * The sender's own message until the server's copy is back on this device: media progress, "sending",
 * "sent" (the server has it; its copy is read back next) or "failed" with a retry
 * (docs/specs/chat-sending.md).
 */
export interface MessageUpload { phase: "preparing" | "uploading" | "sending" | "sent" | "failed"; done: number; total: number; error?: string }
/** A call in the chat history (docs/specs/calls.md). `outgoing`: this account called. */
export interface CallRecord { id?: string; media: "audio" | "video"; outcome: "started" | "completed" | "declined" | "missed" | "cancelled" | "busy" | "failed"; seconds: number; outgoing: boolean; /** A group call's line ("Group voice call · 12 min"). */ group?: boolean }
/**
 * A call's transcript (docs/specs/voice-transcription.md "D. Calls"): sections made on the device
 * of the person who turned transcription on, synced end-to-end encrypted after the call. `speaker`
 * is an app person id ("me" for this account); `at` is seconds into the section.
 */
export interface CallTranscriptLine { speaker: string; at: number; text: string }
export interface CallTranscriptSection { startedAt: number; seconds: number; lines: CallTranscriptLine[] }
export interface CallTranscriptRecord { media: "audio" | "video"; sections: CallTranscriptSection[]; truncated?: boolean; /** The call's id (links its summary). */ call?: string; /** Made in a browser (Whistle): shown as a rough transcript. */ rough?: boolean }
/**
 * A call's AI summary (docs/specs/voice-transcription.md "Summaries"): bullets made on a
 * participant's device from the transcript (Apple Intelligence or an offline model), synced end-to-end
 * encrypted. Shown with the AI sparkle.
 */
/** Who made an AI summary, always on a participant's device: Apple Intelligence, a downloaded model, the browser's model. */
export type SummaryModel = "apple" | "offline" | "browser" | "gemma-4-e2b" | "afm-core-advanced" | "qwen3.5-2b" | "qwen3.5-0.8b";
/** `again`: made with "Summarize again"; it replaces the earlier summary for everyone (the latest wins). */
export interface CallSummaryRecord { call: string; bullets: string[]; model: SummaryModel; again?: boolean }
/**
 * An AI summary of another message's part (`text`, `voice-0`, `pdf-0`), shared end-to-end encrypted with
 * everyone in the chat (core `message_summary_ok`). It shows on its target message, never on its own.
 */
export interface MessageSummaryRecord { target: string; part: string; text: string; model: SummaryModel; again?: boolean }
export type ChatMediaPolicy = { kind: "once" } | { kind: "timed"; seconds: number };
export interface MessageExpiry {
  policy: ChatMediaPolicy;
  status: "unopened" | "sent" | "opened" | "expired";
  ends_at?: number | null;
}
export interface MessageReaction { emoji: string; people: { id: string; name: string }[]; mine: boolean }
/** Metadata and JPEG bytes, obtained by the sender and included in the encrypted chat body. */
export interface LinkPreview { title?: string; thumbnail?: string; /** The page's summary (≤240 characters); the domain comes from the message's link. */ description?: string }
export type MessageAction =
  | { kind: "edit"; message: string; text: string }
  | { kind: "delete" | "open_media" | "close_media"; message: string }
  | { kind: "hide"; messages: string[] }
  | { kind: "clear"; through: number }
  | { kind: "pin"; message: string; pinned: boolean }
  | { kind: "react"; message: string; emoji: string; active: boolean };

/**
 * A space or event named in a chat message with "@" (docs/specs/chat-mentions.md): a snapshot
 * taken when it was sent, carried only inside the encrypted message.
 */
export interface MessageMention { kind: "space" | "event" | "project"; id: string; name: string; /** Events: ISO start. */ startsAt?: string; /** Spaces: city or district; events: the venue. */ area?: string; }
/**
 * A post, event, space or project shared into a chat (docs/specs/chat-shared-items.md): its id and
 * the sender's minimal snapshot, inside the encrypted message. Met and close-friends posts carry
 * no content; the recipient's card loads the post itself.
 */
export type SharedItem =
  | { kind: "post"; id: string; audience: "public" | "met" | "close"; author?: string; authorId?: string; createdAt?: string;
    /** Public posts only. */ text?: string; location?: string; mediaCount?: number; mediaKind?: "image" | "video"; ai?: boolean }
  | { kind: "space" | "event" | "project"; id: string; name?: string; startsAt?: string; area?: string };
export interface Message { place?: import("./chat-place").ChatPlace; /** A post, event, space or project shared into the chat. */ shared?: SharedItem; /** A reply to a profile picture (docs/specs/profile-picture-history.md): its owner and id, not the picture. */ pictureReply?: import("./backend/types").PictureReply; /** Spaces and events named with "@". */ mentions?: MessageMention[]; id: string; /** The first message of an accepted message request (docs/specs/message-requests.md). */ messageRequest?: boolean; sequence?: number; replyTo?: string; linkPreview?: LinkPreview; edited?: boolean; editedAt?: number; deleted?: boolean; /** Its two encrypted copies don't match: a notice instead of a text, shown like a deleted message (docs/specs/chat-same-message.md). */ copiesDiffer?: boolean; pinnedAt?: number; forwarded?: boolean; canEdit?: boolean; canDelete?: boolean; reactions?: MessageReaction[]; expiry?: MessageExpiry; authorId: string; text: string; time: string; sentAt?: string; sticker?: MessageSticker; attachment?: string; /** A call's history line. */ call?: CallRecord; /** A call's transcript sections (shown instead of the text). */ callTranscript?: CallTranscriptRecord; /** A call's AI summary (shown instead of the text). */ callSummary?: CallSummaryRecord; /** An AI summary of another message (shown there). */ messageSummary?: MessageSummaryRecord; /** Group events (joins, leaves, renames …): a system line, not a bubble. */ system?: GroupEvent; /** Photos and videos. */ media?: ChatMedia[]; /** Only on the sender's device while sending. */ upload?: MessageUpload; /** Disappearing messages (docs/specs/disappearing-messages.md): when this message vanishes on every device (ISO). */ expiresAt?: string; }
/**
 * A group chat's details (end-to-end encrypted name and photo; members and admins). Absent for
 * one-to-one chats. `photo` is an object URL (accounts) or a demo photo id; none: generated avatar.
 */
export interface GroupMeta { name: string; photo?: string; photoAi?: boolean; admins: string[]; creatorId: string; /** Most members, you included, where that follows a plan. */ capacity?: number; /** This device waits for another device or an admin to add it. */ pending?: boolean; /** Demo only: the group's invite link (accounts: from the core). */ joinRequests?: import("./group-invite").GroupJoinRequest[];
  inviteLink?: import("./group-invite").GroupInviteLink }
/**
 * Delivered and read receipts of a live chat (docs/specs/chat-receipts.md): per other member how
 * far the chat reached their devices and, while read receipts are on for everyone, how far they
 * read it (server sequences); and the setting with where it comes from.
 */
export interface ChatReceipts {
  readReceipts: boolean;
  setting:
    | { scope: "chat"; mine: boolean; chosen: boolean | null; default: boolean; peer: boolean | null }
    | { scope: "group"; on: boolean; canChange: boolean };
  others: { id: string; delivered: number | null; read: number | null }[];
}

export interface Conversation {
  id: string; personIds: string[]; title: string; unread: number; messages: Message[];
  /** The encrypted journal may have messages before the cached tail. */
  hasOlder?: boolean;
  /** Live chats: delivered and read receipts. */
  receipts?: ChatReceipts;
  deviceReadThrough?: number;
  /** When one of this account's devices last wrote its receipt (chat list). */
  ownReceiptAt?: string;
  /** Group chats only. */
  group?: GroupMeta;
  /** Private group channel linked to a community listing. */
  community?: { id: string; title: string; moderation?: import("./backend/types").CommunityReviewPolicy };
  /**
   * Accounts, direct chats: this device (newly signed in) isn't in the chat's encrypted group
   * yet, so it can read but not send until the other person or another of your devices opens
   * SocialHub (groups: `group.pending`).
   */
  enrolling?: boolean;
  /** Chat list swipe actions (browser-local): pinned first, archived out of the list, muted until an ISO time or "always", a reminder at an ISO time. */
  pinned?: boolean; archived?: boolean; mutedUntil?: string | null; reminder?: string | null;
  /**
   * Reply reminders (lib/reply-reminders.ts). `waitingSince`: from the server for account chats
   * (ISO, or null when you wrote last); demo chats work it out from their messages and keep the
   * time they were first seen waiting in `waitingStamp`. `replyRemindedFor` is the wait this
   * device already reminded about.
   */
  waitingSince?: string | null; waitingStamp?: string; replyRemindedFor?: string;
  /**
   * Account chats: the chat runs on the hybrid post-quantum suite for every member (from the core's
   * chat list, derived from this device's MLS group; lib/encryption-label.ts). Unset: classical.
   */
  postQuantum?: boolean;
  /**
   * Account chats (docs/specs/chat-list.md): the server sequence the shown last message belongs
   * to, and whether that last message is still being loaded (the row shows a placeholder line
   * instead of "Say hello", which would be wrong for a chat with history).
   */
  listSequence?: number; previewPending?: boolean;
  /** Account chats: the server's time of the last message this account can see, sent or received (ISO; docs/specs/chat-list.md "Order"). */
  lastActivityAt?: string;
  /**
   * A message request in the regular chat UI (lib/request-chats.ts): `draft` until the first
   * message is sent, then `pending` (waiting for them) until they accept.
   */
  request?: { personId: string; state: "draft" | "pending"; /** Just scanned: the first message makes the connection (scan-chats.ts). */ scan?: boolean };
  /**
   * Disappearing messages (docs/specs/disappearing-messages.md): seconds after sending that new
   * messages vanish for everyone (unset or 0: off). Accounts: from the core
   * (`chat_disappearing`), with `disappearingCanChange` (groups: admins only).
   */
  disappearing?: number; disappearingCanChange?: boolean;
  /**
   * A 1:1 chat started through a profile link (docs/specs/profile-links.md): `received` when
   * they opened your link, `sent` when you opened theirs. Never means you've met.
   */
  link?: "received" | "sent";
  /**
   * 1:1 account chats: whether the other person is marked as met (an active connection, from
   * the server). Only then can you call (lib/calls/met.ts; docs/specs/calls.md).
   */
  met?: boolean;
}
export type Section = 'home' | 'people' | 'posts' | 'events' | 'spaces' | 'chats' | 'add_contact' | 'profile';

export interface SharePreset {id:string;name:string;displayName:string;channels:string[];color:string;}
export interface Project {
  id: string;
  title: string;
  description: string;
  image: string;
  memberIds: string[];
  spaceId: string;
  postIds?: string[];
  eventIds?: string[];
  following?: boolean;
  /** Real or composed projects: the stored body and who may see it. */
  body?: ProjectBody;
  audience?: Exclude<ItemAudience, 'invited'>;
  ownerId?: string;
  own?: boolean;
  links?: { url: string; label?: string }[];
  interests?: string[];
  /** Media count (the media themselves are in the post media store under the project id). */
  mediaCount?: number;
  ai?: boolean;
  status?: PostStatus;
  moderationReason?: string;
}
export interface ProjectBody { starts_at?: string; location?: string; title: string; text: string; links?: { url: string; label?: string }[]; interests?: string[]; }

export type ContactPlatform = 'instagram' | 'whatsapp' | 'signal' | 'telegram' | 'linkedin' | 'tiktok' | 'bluesky' | 'mastodon' | 'link' | 'text';
/** How an account was added; `shared` = the person shared it in their encrypted private profile (QR scan). */
export type AccountSource = 'camera' | 'photo' | 'paste' | 'typed' | 'shared';
/** One scanned/pasted account. `raw` is exactly what was scanned; the rest is derived for display. */
export interface LinkedAccount { id: string; platform: ContactPlatform; kind: string; raw: string; href: string | null; label: string; handle?: string; phone?: string; note?: string; addedAt: string; via: AccountSource; }
export interface ContactLocation { latitude: number; longitude: number; accuracy: number; }
/** Where two people met: a nearby OSM place, a searched place, typed text or just coordinates. */
export interface MeetingPlace { name: string; category?: string; streetAddress?: string; postcode?: string; osmId?: string; /** The SocialHub space (or an event's venue space) this place is, when it is one. */ spaceId?: string; /** The SocialHub event this place is (docs/specs/met-default.md). */ eventId?: string; date?: string; address?: string; city?: string; country?: string; latitude?: number; longitude?: number; source: 'nearby' | 'search' | 'typed' | 'here'; }
export type HomeVisibility = "close_friends" | "met";
export interface GeoPoint { latitude: number; longitude: number; }
/** Home address picked from street-level search (Photon) or typed. Sensitive: kept in browser storage only, never in URLs or logs. */
export interface HomeAddress { label: string; street?: string; housenumber?: string; postcode?: string; city?: string; country?: string; latitude?: number; longitude?: number; source: 'search' | 'typed'; }
/** Browser-local contact. Older entries may only carry name/email/phone/notes (manual form) or context/location (first quick-add prototype). */
export interface SavedContact { imported?: boolean; notMet?: boolean; importSource?: "signal" | "telegram" | "screenshot" | "addressBook"; id: string; name: string; email: string; phone: string; notes: string; /** A birthday entered by hand or read from the phone contact card; private to you. */ birthday?: import("./birthdays").BirthdayDay; accounts?: LinkedAccount[]; addedAt?: string; updatedAt?: string; photoId?: string; backgroundId?: string; homeCities?: string[]; meetingPlace?: MeetingPlace | null; homeAddress?: HomeAddress | null; homeCityPoints?: Record<string, GeoPoint>; context?: string; location?: ContactLocation | null; /** Highlighted as a close friend (ring + star badge) in the profile, grid and map. */ closeFriend?: boolean; /** The owner's order of ways to reach the contact (platform keys, first = used by Message). Part of the encrypted contact data. */ messengerOrder?: string[]; }
