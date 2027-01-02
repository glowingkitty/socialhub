import { sendsFilesAsGuest } from "../plan-limits";
import { lookDue } from "../chat-enrolment";
import { windowOf, type CheckinAudience, type CheckinSettings, type PeerSpaceCheckin, type SpaceCheckin } from "../checkins";
import { devicePause, isDevicePaused, setDevicePaused } from "../device-pause";
import { events, record } from "#lib/diagnostics/log";
import { applyJoined, interestedIds } from "../join-state";
import { publicPhotoUrl, publicPostView, registerPublicPostMedia, type PublicPost } from "./public-posts";
import { applyPublicProfile, directoryPerson, forgetDirectory, ownPublic, setDirectoryAccount, type DirectoryEntry, type DirectoryPage } from "../public-directory";
import { privateRecordFor, profileLinkAccount, PROFILE_LINK } from "../private-messengers";
/**
 * The real backend (hidden test build only): the shared Rust client core in a Worker.
 * This module is the only code that talks to the worker; it maps core results into the UI's
 * observable `demo` store, so pages render real contacts and posts exactly like fixtures.
 */
import { fold, fromWire, normalizeTag, splitInterests, toWire } from "../interests";
import { demo, emptyDraft, notify, personById, type ContactDraft } from "../demo";
import { sharedFromWire, wireShared } from "../shared-item-wire";
import { circleContext } from "../circles";
import { cityPoint } from "../places";
import { setPhotoLoader } from "../photo-store";
import { forgetIdentityKey, rememberIdentityKey } from "../generated-avatar";
import { avatarSrc } from "../media";
import { LOADING_AVATAR, pendingRetryMs } from "../private-media-loading";
import { banners } from "../notifications";
import { changed, observable } from "../store";
import type { GroupJoinRequest } from "../group-invite";
import { ownPictureSizes } from "../profile-picture-sizes";
import { dropFormerBackgrounds, forgetBackgrounds, profileBackgrounds, refreshOwnBackgrounds, refreshPeerBackgrounds } from "./real-backgrounds";
import type { CallRecord, ChatReceipts, Conversation, GroupEvent, GroupMeta, MessageSticker, OwnMessageSticker, Post, PostLocation, PostStatus, SavedContact } from "../types";
import { GROUP_MEMBER_MAX, groupAvatar, messagePreview } from "../group-chats";
import { STICKER_PACKS } from "../stickers";
import { savedVoiceTranscript } from "../voice-transcripts";
import { chatListOrder, isMuted } from "../chat-actions";
import { forgetRemoteMedia, registerRemoteMedia } from "../demo-post-store";
import { takeEarlyCore } from "./core-early";
import { claimCode, holdsClaim } from "../connect-claim";
import { installBackend } from "./index";
import { hasOwnDetails } from "./own-details";
import { isLastSeen, lastSeenState, timezoneOffset } from "../last-seen";
import { loadLockdown, registerLockdownCore } from "../lockdown";
import { historySetupDue, NEW_DEVICE_OPS } from "../history-prompt";
import { t } from "#lib/i18n";
import type { PlainMessageKey } from "./errors";
import { API_URL } from "./mode";
import { fetchShortLink } from "../short-link";
import { pickedMeetingFor } from "../met-context";
import { homeFromPlace, sharedToDraft, toCoreForm, toCorePlace, toSavedContact } from "./contact-map";
import type { CommunityBackend, CommunityRequest, CommunityView, GroupBackend, GroupPhoto, SpaceCommunity } from "./types";
import type { DiscoverySettings, PublicProfileFields } from "./types";
import type { PictureReply, PictureVerification, PictureVisibility, ProfilePicture } from "./types";
import type { BufferView, CrosspostProblem, CrosspostResult } from "../crosspost";
import type { Backend, NotificationSwitches, RemindersBackend, CoreConnection, CoreContact, CorePerson, CorePost, CoreStatus, CoreSyncResult, ModerationStanding, PostModeration, ProfileImageKind, SharedProfile, HomeAddressView, CorePlace } from "./types";
import type { EventAttendee, EventJoining, ItemNotice, ItemSave, PublishProgress, PublishResult, RemovalReceipt, ReportAnswer } from "./types";
import { isBlocked, syncBlocks } from "../blocks";
import type { PreparedPostMedia } from "../demo-post-media";
import type { EventItem, ListingSource, Project, SpaceItem, SpacePhoto } from "../types";
import { itemProjects, linkHost, toConference, toEventItem, toProject, type ConferenceWire, type CoreItemView } from "../gatherings";
import { createMediaUploads } from "./post-uploads";
import { createSyncedDrafts } from "./post-drafts-real";
import { clearChatList, loadChatList, saveChatList, sealedRecord, type CachedChat, type CachedPerson } from "./chat-list-cache";
import type { PageQuery } from "./chat-page-store";
import { chatReadAt, onReconnect } from "../offline";
import { lastPreviewMessage } from "../message-summary";
import { forgetDiscovery } from "../people-discovery";
import { cachedMediaLoader, cancelFeedSave, clearFeed, FEED_AVATAR_LIMIT, loadFeed, makeFeedSnapshot, restoreFeedMedia, scheduleFeedSave, type FeedSnapshot } from "./feed-cache";
import { chatListStatus } from "../chat-list-status";
import { subscribeStore } from "../store";
import { discardPostDraft } from "../post-draft-store";
import { discardVoiceDrafts } from "../voice-session";
import { dropPush } from "../web-push";
import type { PushTestWire } from "../push-test";
import { videoMinutes, type PostQuota } from "../post-quota";
import type { BillingInterval, BillingStatus, PaidPlan } from "../billing";
import { shareUrl } from "../share-link";
import { inviteUrl } from "../invite-link";
import { profileLinkUrl } from "../profile-link";
import { sharedAuthor } from "../shared-post";
import { forgetGuestJoins, guestJoins, rememberGuestJoin } from "../guest-joins";
import { localProfile, requireLocalProfile, setLocalName, setLocalUsername, type ProfileDetail, type ProfileReason } from "../local-profile";
import { displayName, pollSocial, social, startSocial, stopSocial, type MessageRequest, type PendingRequest } from "../social";

export const session = observable({
  /**
   * `elsewhere`: another live tab has the device open; this tab browses like signed out and asks
   * "Use here" at the first step that opens the encrypted state. `passive`: this tab had it and
   * handed it over; it shows the full-screen "open in another tab" state.
   */
  ownPrivateMissing: false,
  phase: "starting" as "starting" | "signed_out" | "guest" | "signed_in" | "elsewhere" | "passive" | "failed",
  status: null as CoreStatus | null,
  error: "",
  /** WASM download+compile and journal restore times of this page load. */
  timings: null as { wasm_ms: number; restore_ms: number } | null,
  lastSync: "",
  pending: 0,
  peopleSearchAllowed: false,
  feedCursor: null as number | null,
});

let worker: Worker | null = null;
let nextId = 1;
/**
 * Test runs and scripts against a shared server set `localStorage["socialhub-test-account"]` to the
 * server's test-account secret (`1` on development servers) before the app starts: accounts this
 * browser creates are then test accounts, hidden from real people and erased a day later
 * (docs/specs/test-accounts.md). Servers ignore any other value.
 */
const TEST_ACCOUNT = (() => {
  try {
    const value = localStorage.getItem("socialhub-test-account") ?? "";
    return /^[\x21-\x7e]{1,256}$/.test(value) ? value : null;
  } catch {
    return null;
  }
})();
type CoreDispatch = { signal?: AbortSignal; onStart?: () => void };
const waiting = new Map<number, { resolve: (v: unknown) => void; reject: (e: Error) => void; dispatch?: CoreDispatch }>();

/** One core call in the worker. Errors carry the core's error code (`401: …`, `invalid_phone`). */
export function core<T = unknown>(op: string, args: object = {}, bytes?: ArrayBuffer, dispatch?: CoreDispatch): Promise<T> {
  if (dispatch?.signal?.aborted) return Promise.reject(dispatch.signal.reason);
  if (!worker) return Promise.reject(new Error("core_not_started"));
  const id = nextId++;
  return new Promise<T>((resolve, reject) => {
    // Signed in on a new device: offer to bring the chat history (docs/specs/chat-history.md).
    const done = (value: unknown) => {
      if (NEW_DEVICE_OPS.has(op) && (value as { signed_in?: boolean } | null)?.signed_in) historySetupDue();
      resolve(value as T);
    };
    const failed = (error: Error) => {
      const stage = op === "contacts_sync" || op === "contact_invites_sync" ? 1 :
        op === "chat_sync" || op === "chat_history" || op === "relay_pull" ? 2 :
        op === "peer_cards_sync" || op === "profile_shared_sync" ? 3 : 0;
      if (stage !== 0 && !dispatch?.signal?.aborted) record(events.sync, stage);
      reject(error);
    };
    waiting.set(id, { resolve: done, reject: failed, dispatch });
    worker!.postMessage({ id, op, args, bytes, cancellable: !!(dispatch?.signal || dispatch?.onStart), apiUrl: API_URL, testAccount: TEST_ACCOUNT }, bytes ? [bytes] : []);
  });
}

// Lockdown mode lives in the encrypted preferences record (docs/specs/lockdown.md).
registerLockdownCore((command, args) => core(command, args), () => session.status?.account?.id);

// ---- hydration: core results → the UI store -------------------------------------------------

function applyContacts(list: CoreContact[]) {
  demo.contacts = list.map(toSavedContact).sort((a, b) => (b.addedAt ?? "").localeCompare(a.addedAt ?? ""));
  session.pending = list.filter((c) => c.sync === "pending").length;
}
export async function refreshContacts() {
  applyContacts(await core<CoreContact[]>("contacts"));
}
const AUTHOR_PREFIX = "acct:";
const personId = (id: string) => id === (session.status?.account?.id ?? cachedAccount) ? "me" : AUTHOR_PREFIX + id;

/**
 * A connection's private name (how they introduce themselves), else the username they sent
 * end-to-end encrypted, else their account username.
 */
// Someone you haven't met (a message request) has no private or card name: keep the public
// name the People directory gave them rather than falling back to the username.
/** Public names from message requests (sent or received, accepted ones too), by person id. */
const requestNames = new Map<string, string>();
const publicName = (id: string) => {
  const key = personId(id);
  return demo.people.find((p) => p.id === key && p.publicDirectory && !p.connected)?.name || requestNames.get(key);
};
// Names from end-to-end encrypted peer cards (social.names, from `peer_cards_sync`): a chat's
// member list doesn't carry them, so someone who wrote through your profile link (not a
// connection) would otherwise show as "Someone".
const peerName = (person: CorePerson) =>
  person.private_name || displayName(person.id, person.card_name || social.names[person.id] || publicName(person.id) || person.username || person.group_name);

/**
 * The accounts this one is connected with, as the server last answered in this session. Undefined
 * until it has: a question on its way or one that failed says nothing about anybody.
 */
let connectedIds: ReadonlySet<string> | undefined;
/**
 * Known not to be a connection (any more), or blocked: what they show to people they've met isn't for
 * this account. The core keeps the last card of a former connection and still offers its photo and name.
 */
const notConnected = (id: string) => (!!connectedIds && !connectedIds.has(id)) || isBlocked(personId(id));
export const notConnectedPerson = (person: string) => notConnected(person.slice(AUTHOR_PREFIX.length));
/** Names from the cards; the private ones only of connections. */
let cardNames: { names: Record<string, string>; private_names?: Record<string, string> } = { names: {} };
const shownNames = () => ({ ...cardNames.names, ...Object.fromEntries(Object.entries(cardNames.private_names ?? {}).filter(([id]) => !notConnected(id))) });

function displayPerson(person: CorePerson) {
  rememberIdentityKey(personId(person.id), person.signing_public_key);
  // No photo: avatar "" shows the generated avatar of their public key (lib/generated-avatar.ts).
  return { id: personId(person.id), name: peerName(person), handle: person.username, location: "",
    tagline: "", about: "", avatar: "", cover: "", connected: false,
    following: false, mutual: 0, interests: fromWire(person.interests) };
}

/**
 * "You've both met" from the core: each connection's peer card carries salted hashes of their
 * connections, matched on this device against ours (only matches come back, no lists).
 */
function applyMutuals(mutuals: Record<string, string[]> | undefined) {
  if (!mutuals) return;
  for (const person of demo.people) {
    if (!person.id.startsWith(AUTHOR_PREFIX)) continue;
    const peer = person.id.slice(AUTHOR_PREFIX.length);
    const ids = (notConnected(peer) ? [] : mutuals[peer] ?? []).map(personId);
    if (JSON.stringify(ids) !== JSON.stringify(person.mutualIds ?? [])) person.mutualIds = ids;
  }
}

function rememberPerson(person: CorePerson) {
  const id = personId(person.id);
  if (id !== "me") rememberIdentityKey(id, person.signing_public_key);
  if (id !== "me" && !demo.people.some((entry) => entry.id === id)) {
    demo.people.push({ id, name: peerName(person), handle: person.username ? `@${person.username}` : "", location: "", tagline: "", about: "", avatar: "", cover: "", connected: false, following: false, mutual: 0, interests: fromWire(person.interests), guest: person.anonymous === true || undefined });
  } else if (id !== "me") {
    // A newer end-to-end username replaces the shown name (the generated avatar follows the key).
    const entry = demo.people.find((p) => p.id === id)!;
    if (person.anonymous !== undefined && !!entry.guest !== person.anonymous) entry.guest = person.anonymous || undefined;
    if (person.username && entry.handle !== `@${person.username}`) entry.handle = `@${person.username}`;
    const interests = fromWire(person.interests);
    if (interests.join("\n") !== entry.interests.join("\n")) entry.interests = interests;
    const name = peerName(person);
    if (entry.name !== name) {
      entry.name = name;
      for (const chat of demo.conversations) if (!chat.group && chat.personIds.length === 1 && chat.personIds[0] === id) chat.title = name;
    }
  }
  return id;
}
/**
 * Home addresses from connections' peer cards (docs/specs/people-map.md): a card carries one only
 * when its owner lets this account see it, so whatever arrives is shown as allowed.
 */
function applyPeerHomes(homes: Record<string, CorePlace>) {
  for (const person of demo.people) {
    if (!person.id.startsWith(AUTHOR_PREFIX)) continue;
    const place = homes[person.id.slice(AUTHOR_PREFIX.length)];
    const home = place ? homeFromPlace(place) : undefined;
    if (JSON.stringify(person.homeAddress) === JSON.stringify(home)) continue;
    if (home) {
      person.homeAddress = home;
      person.homeAddressVisibility = "met";
    } else {
      delete person.homeAddress;
      delete person.homeAddressVisibility;
    }
  }
}
/** The own home address and who sees it (its own encrypted record). */
function applyOwnHome(view: HomeAddressView) {
  if (view.address) {
    demo.me.homeAddress = homeFromPlace(view.address);
    demo.me.homeAddressVisibility = view.visibility;
  } else {
    delete demo.me.homeAddress;
    delete demo.me.homeAddressVisibility;
  }
}
export async function refreshConnections() {
  if (session.phase !== "signed_in" && !session.status?.guest_online) return;
  const [rows, { people }] = await Promise.all([
    core<CoreConnection[]>("connections").then((rows) => {
      connectedIds = new Set(rows.map(({ peer }) => peer.id));
      return rows;
    }),
    session.phase === "guest" ? { people: [] } : core<{ people: CorePerson[] }>("following"),
  ]).catch((error) => {
    // Nobody counts as removed without an answer. Without a network the pictures of the last visit show.
    dropFormerConnections();
    if (connectedIds || !navigator.onLine || /transport_failed/.test(String(error))) showHeldAvatars();
    throw error;
  });
  const following = new Set(people.map(rememberPerson));
  const connections = new Map(rows.map(({ peer, close }) => [rememberPerson(peer), close]));
  const connectedAt = new Map(rows.map(({ peer, connected_at }) => [personId(peer.id), connected_at ?? undefined]));
  for (const peer of [...people, ...rows.map(({ peer }) => peer)]) {
    const person = demo.people.find(({ id }) => id === personId(peer.id));
    if (person && JSON.stringify(person.filterProfile) !== JSON.stringify(peer.filter_profile ?? undefined)) {
      person.filterProfile = peer.filter_profile ?? undefined;
    }
  }
  for (const person of demo.people) {
    if (!person.id.startsWith(AUTHOR_PREFIX)) continue;
    person.following = following.has(person.id);
    person.connected = connections.has(person.id);
    person.closeFriend = connections.get(person.id) ?? false;
    // The chooser puts the newest connections first (lib/chat-candidates.ts).
    const at = connectedAt.get(person.id);
    if (person.connectedAt !== at) person.connectedAt = at;
  }
  for (const chat of demo.conversations) {
    if (!chat.group && !chat.request && chat.personIds[0]?.startsWith(AUTHOR_PREFIX)) {
      chat.met = connections.has(chat.personIds[0]);
    }
  }
  dropFormerConnections();
  showHeldAvatars();
  void refreshPeerImages();
  void refreshPeerBackgrounds();
  schedulePeerInterests();
}
/**
 * Whoever is no longer connected: their private photo, background, name and About me leave this device's
 * memory and the saved posts now, not with the next answers. The public ones follow. What you wrote about
 * them yourself (your contact entry, where you met) stays.
 */
function dropFormerConnections() {
  let dropped = false;
  for (const [id, { kind, url }] of peerImages) {
    if (kind !== "private" || !notConnected(id)) continue;
    dropped = true;
    // Asked for again until an answer comes.
    peerImages.set(id, { key: "", url: null, ai: false, at: 0, kind: null, loading: true });
    const person = demo.people.find((entry) => entry.id === personId(id));
    if (person) person.avatar = LOADING_AVATAR;
    if (!url) continue;
    if (banners.list.some(({ avatar }) => avatar === url))
      banners.list = banners.list.map((banner) => banner.avatar === url ? { ...banner, avatar: "" } : banner);
    URL.revokeObjectURL(url);
    dropSized(url);
    thumbs.delete(url);
  }
  for (const id of heldAvatars.keys()) if (notConnected(id)) dropped = heldAvatars.delete(id);
  // A saved photo without its kind may be the private one.
  for (const [id, url] of cachedFeedAvatars) {
    if (!notConnected(id)) continue;
    dropped = cachedFeedAvatars.delete(id);
    const person = demo.people.find((entry) => entry.id === personId(id));
    if (person?.avatar === url) person.avatar = LOADING_AVATAR;
    URL.revokeObjectURL(url);
    thumbs.delete(url);
  }
  for (const [id, { owner, url }] of pastPictureUrls) {
    if (!owner || !notConnected(owner)) continue;
    pastPictureUrls.delete(id);
    void url.then((shown) => shown && URL.revokeObjectURL(shown));
  }
  const names = shownNames();
  if (JSON.stringify(names) !== JSON.stringify(social.names)) social.names = names;
  for (const person of demo.people) {
    if (!person.id.startsWith(AUTHOR_PREFIX)) continue;
    const id = person.id.slice(AUTHOR_PREFIX.length);
    if (!notConnected(id)) continue;
    const name = knownNames.get(id);
    if (name && person.name === name && social.names[id] !== name) {
      person.name = displayName(id, requestNames.get(person.id) || person.handle?.replace(/^@/, ""));
      for (const chat of demo.conversations) if (!chat.group && chat.personIds.length === 1 && chat.personIds[0] === person.id) chat.title = person.name;
    }
    peerInterestsAt.delete(person.id);
    for (const key of ["verified", "privateFilterProfile", "privateInterests", "privateAbout", "privateHomeCity", "currentCity", "privateStory",
      "homeAddress", "homeAddressVisibility", "mutualIds"] as const) if (person[key] != null) delete person[key];
  }
  dropFormerBackgrounds();
  if (dropped) saveFeedSoon();
}

/**
 * A connection's private interests come with their end-to-end encrypted private profile
 * (`private_profile_refresh`, opened on this device with the key from their peer card). Refreshed
 * at most every few minutes per person; failures leave what was shown.
 */
const peerInterestsAt = new Map<string, number>();
const PEER_INTERESTS_MS = 5 * 60_000;
/** After a failed refresh (no peer card yet), try again sooner. */
const PEER_INTERESTS_RETRY_MS = 30_000;
/**
 * Throttled: runs at once, then a burst of connection refreshes in the next two seconds (accepting,
 * social events) becomes one more run at its end instead of one per refresh.
 */
let peerInterestsTimer: ReturnType<typeof setTimeout> | undefined;
let peerInterestsAgain = false;
function schedulePeerInterests() {
  if (peerInterestsTimer) {
    peerInterestsAgain = true;
    return;
  }
  void refreshPeerInterests();
  peerInterestsTimer = setTimeout(() => {
    peerInterestsTimer = undefined;
    if (peerInterestsAgain) {
      peerInterestsAgain = false;
      schedulePeerInterests();
    }
  }, 2_000);
}
async function refreshPeerInterests() {
  const now = Date.now();
  const due = demo.people.filter((person) => person.id.startsWith(AUTHOR_PREFIX) && person.connected
    && now - (peerInterestsAt.get(person.id) ?? 0) > PEER_INTERESTS_MS);
  for (const person of due) {
    peerInterestsAt.set(person.id, now);
    try {
      const { shared } = await core<{ shared: SharedProfile }>("private_profile_refresh", { peer_id: person.id.slice(AUTHOR_PREFIX.length) });
      if (notConnectedPerson(person.id)) continue;
      if (JSON.stringify(person.privateFilterProfile) !== JSON.stringify(shared.filter_profile ?? undefined))
        person.privateFilterProfile = shared.filter_profile ?? undefined;
      const keys = fromWire(shared.interests);
      if (keys.join("\n") !== (person.privateInterests ?? []).join("\n")) person.privateInterests = keys;
      // Their "about me" and home city for people they've met (About me).
      const about = shared.note?.trim() || undefined;
      if (person.privateAbout !== about) person.privateAbout = about;
      const city = shared.home_city?.name?.trim() || undefined;
      if (person.privateHomeCity !== city) person.privateHomeCity = city;
      // Where they are now, if they share it with people they've met (people-location.md).
      const now = shared.location?.city?.trim() || null;
      if ((person.currentCity ?? null) !== now) person.currentCity = now;
      // Their About me story's private items (lib/about-story.ts).
      if (JSON.stringify(person.privateStory ?? []) !== JSON.stringify(shared.story ?? [])) person.privateStory = shared.story ?? [];
    } catch {
      // No key yet (no peer card) or nothing published: keep what is shown, retry soon.
      peerInterestsAt.set(person.id, now - PEER_INTERESTS_MS + PEER_INTERESTS_RETRY_MS);
    }
  }
}

/** Your own interests: public from the account, private from your encrypted private profile. */
async function refreshOwnInterests(account?: { interests?: CorePerson["interests"] }) {
  if (account) demo.me.interests = fromWire(account.interests);
  // Lockdown turned on on another device also counts here, before Settings was ever opened.
  void loadLockdown().catch(() => {});
  try {
    const { shared } = await core<{ shared?: SharedProfile }>("profile");
    demo.me.privateInterests = fromWire(shared?.interests);
    demo.me.privateFilterProfile = shared?.filter_profile ?? undefined;
    // About me: the text and home city for people you've met (end-to-end encrypted).
    demo.me.privateAbout = shared?.note?.trim() || undefined;
    demo.me.privateHomeCity = shared?.home_city?.name?.trim() || undefined;
    if (session.phase === "signed_in") void core<HomeAddressView>("home_address").then(applyOwnHome).catch(() => {});
  } catch {
    demo.me.privateInterests = [];
  }
}
/** Check ids of custom tags that passed the public check in this session (the server wants one per new public tag). */
const publicTagChecks = new Map<string, string>();
const interests: NonNullable<Backend["interests"]> = {
  publicAllowed: () => session.phase === "signed_in",
  async check(tag, visibility) {
    if (visibility === "private") await ensureGuestIdentity("share");
    const result = await core<{ ok: boolean; curated?: string; check_id?: string; tag?: string; reason?: string; strike?: boolean }>(
      "interest_check", { tag: normalizeTag(tag), kind: visibility });
    if (!result.ok) return { ok: false, reason: result.reason || t("errors.tagNotAllowed"), strike: !!result.strike };
    if (result.curated) return { ok: true, curated: result.curated };
    const checked = result.tag ?? normalizeTag(tag);
    if (visibility === "public" && result.check_id) publicTagChecks.set(fold(checked), result.check_id);
    return { ok: true, tag: checked };
  },
  async save(list) {
    const { interests: publicKeys, privateInterests } = splitInterests(list);
    if (session.phase === "signed_in") {
      const wire = toWire(publicKeys);
      const result = await core<{ interests?: CorePerson["interests"] }>("public_interests_set", {
        ids: wire.ids,
        custom: wire.custom.map((tag) => ({ tag, check_id: publicTagChecks.get(fold(tag)) ?? null })),
      });
      demo.me.interests = fromWire(result.interests);
    } else if (publicKeys.length) {
      throw new Error(t("errors.publicInterestsNeedAccount"));
    }
    await ensureGuestIdentity("share");
    const { shared } = await core<{ shared?: SharedProfile }>("profile");
    const next = { ...(shared ?? {}), interests: privateInterests.length ? toWire(privateInterests) : null };
    const saved = (await core<{ shared?: SharedProfile }>("profile_shared_set", { shared: next })).shared;
    demo.me.privateInterests = fromWire(saved?.interests);
  },
};

// ---- profile images (accounts only) -------------------------------------------------------

type ImageStatus = {
  public: { version: number; ai: boolean; ai_generated?: number | null; sizes?: number } | null;
  private: boolean;
  private_revision?: string | null;
  /**
   * A private picture exists for this viewer but isn't on this device yet (replaced on another own
   * device, or a connection's newer card on its way): loading, never the public picture.
   */
  pending?: boolean;
  /** Changes with the private picture this device shows (null: none). */
  private_key?: string | null;
  /** Profile verification of the private image this device shows (the core checks the hash). */
  verified?: { verified_at: number; expires_at: number } | null;
  /** Sizes of each picture: 3, or 2 for one saved before the three sizes (null: none). */
  sizes?: { public: number | null; private: number | null };
};
/** Own thumbnails have a sealed copy for cold starts and an object URL for the current page. */
type OwnThumbnail = { bytes: Uint8Array<ArrayBuffer>; ai: boolean; sizes: number };
type OwnPhotoSnapshot = {
  v: number;
  account: string;
  savedAt: string;
  privatePhoto: OwnThumbnail | null;
  publicPhoto: OwnThumbnail | null;
  privateKey: string | null;
  publicVersion: number | null;
};
const ownPhotoVault = sealedRecord<OwnPhotoSnapshot>("socialhub-own-photo-v1", "socialhub-own-photo", 1);
const ownImages: Record<ProfileImageKind, (OwnThumbnail & { url: string }) | null> = { private: null, public: null };
let ownPhotoWrites = Promise.resolve();
let ownPhotoOpening: Promise<void> | undefined;
let ownPhotoRefresh: Promise<void> | undefined;
let ownPhotoGeneration = 0;

function saveOwnPhotos(account: string | undefined) {
  if (!account || session.phase !== "signed_in" || session.status?.account?.id !== account) return;
  const thumbnail = (kind: ProfileImageKind): OwnThumbnail | null => {
    const photo = ownImages[kind];
    return photo && { bytes: photo.bytes, ai: photo.ai, sizes: photo.sizes };
  };
  const privatePhoto = thumbnail("private"), publicPhoto = thumbnail("public");
  const snapshot = { account, privatePhoto, publicPhoto, privateKey: ownPrivateKey, publicVersion: ownPublicVersion };
  ownPhotoWrites = ownPhotoWrites.then(() => privatePhoto || publicPhoto ? ownPhotoVault.save(snapshot) : ownPhotoVault.clear()).catch(() => {});
}

function clearOwnPhotos() {
  ownPhotoWrites = ownPhotoWrites.then(() => ownPhotoVault.clear()).catch(() => {});
  return ownPhotoWrites;
}

async function restoreOwnPhotos(account: string | undefined) {
  if (!account) return;
  const generation = ownPhotoGeneration;
  const snapshot = await ownPhotoVault.load();
  if (!snapshot || generation !== ownPhotoGeneration || session.phase !== "signed_in" || session.status?.account?.id !== account) return;
  if (snapshot.account !== account) {
    await clearOwnPhotos();
    return;
  }
  if (ownImages.private || ownImages.public) return;
  setOwnImage("private", snapshot.privatePhoto);
  setOwnImage("public", snapshot.publicPhoto);
  ownPrivateKey = snapshot.privateKey;
  ownPublicVersion = snapshot.publicVersion;
  applyOwnAvatar();
}
/** People's shown image: the private one for connections (decrypted here), else the public one. */
const peerImages = new Map<string, { key: string; url: string | null; ai: boolean; at: number; kind: ProfileImageKind | null; loading?: boolean }>();
const cachedFeedAvatars = new Map<string, string>();
/**
 * Medium and large sizes, loaded when a place needs them (`profileImages.sized`), by
 * "<person>|<small url>|<size>": a new picture has a new small URL, so stale entries are dropped.
 */
const sizedImages = new Map<string, Promise<string | null>>();
function dropSized(shown: string | null | undefined) {
  if (!shown) return;
  for (const [key, url] of sizedImages)
    if (key.split("|")[1] === shown) {
      sizedImages.delete(key);
      void url.then((u) => u && URL.revokeObjectURL(u));
    }
}
const PEER_IMAGE_MS = 5 * 60_000;
/** Own pictures are checked again this often (and on focus after OWN_FOCUS_MS): another own device may replace them. */
const OWN_IMAGE_MS = 3 * 60_000;
const OWN_FOCUS_MS = 30_000;
let lastOwnImagePoll = 0;
/** The own private picture is pending (lib/private-media-loading.ts): shown as loading. */
let ownPrivatePending = false;
/** What the shown own pictures are (`private_key`, public version): nothing is downloaded again until it changes. */
let ownPrivateKey: string | null = null;
let ownPublicVersion: number | null = null;
let ownRetry: ReturnType<typeof setTimeout> | undefined;
let ownRetryAttempt = 0;
let peerRetry: ReturnType<typeof setTimeout> | undefined;
let peerRetryAttempt = 0;
let privateImageVersions: Record<string, string> = {};
let lastPeerImagePoll = 0;
let peerImageRefresh: Promise<void> | undefined;
let peerImageGeneration = 0;

async function imageUrl(person: string, kind: ProfileImageKind, size: "small" | "medium" | "large" = "small") {
  const bytes = await core<ArrayBuffer>("profile_image", { person, kind, size });
  return URL.createObjectURL(new Blob([bytes], { type: "image/jpeg" }));
}
function setOwnImage(kind: ProfileImageKind, image: OwnThumbnail | null) {
  const old = ownImages[kind]?.url;
  if (old) {
    URL.revokeObjectURL(old);
    dropSized(old);
  }
  const url = image ? blobUrl(image.bytes) : null;
  ownImages[kind] = image && url ? { ...image, url } : null;
  ownPictureSizes[kind] = image?.sizes ?? 0;
  return url;
}
/** Own avatar: the private photo (you see what people you've met see), else the public one. */
function applyOwnAvatar() {
  if (session.phase !== "signed_in") return;
  // A private picture on its way is never replaced by the public one.
  const shown = ownPrivatePending ? null : ownImages.private ?? ownImages.public;
  demo.me.avatar = ownPrivatePending ? LOADING_AVATAR : shown?.url ?? "";
  demo.me.avatarAi = !ownPrivatePending && !ownImages.private && !!ownImages.public?.ai;
  demo.me.publicAvatar = ownImages.public?.url ?? "";
  demo.me.publicAvatarAi = !!ownImages.public?.ai;
}
/**
 * The own pictures: after sign-in, every few minutes and on focus (another own device may have
 * replaced them; docs/specs/profile-images.md "Own devices"). A picture downloads only when it
 * changed. A private one that is pending or fails to download shows as loading and is asked for
 * again with backoff; it never falls back to the public picture.
 */
function refreshOwnImages() {
  if (ownPhotoRefresh) return ownPhotoRefresh;
  const refresh = (async () => {
    await ownPhotoOpening;
    await syncOwnImages();
  })().finally(() => {
    if (ownPhotoRefresh === refresh) ownPhotoRefresh = undefined;
  });
  return ownPhotoRefresh = refresh;
}

async function syncOwnImages() {
  if (session.phase !== "signed_in") return;
  const generation = ownPhotoGeneration;
  const before = [ownImages.private, ownImages.public];
  lastOwnImagePoll = Date.now();
  const account = session.status?.account?.id;
  const status = await core<ImageStatus>("profile_image_status", { person: "me" });
  const privateKey = status.private ? status.private_key ?? "" : null;
  const publicVersion = status.public?.version ?? null;
  const needPrivate = status.private && (privateKey !== ownPrivateKey || !ownImages.private);
  const needPublic = !!status.public && (publicVersion !== ownPublicVersion || !ownImages.public);
  const loadThumbnail = (kind: ProfileImageKind) =>
    core<ArrayBuffer>("profile_image", { person: "me", kind, size: "small" }).catch(() => null);
  const [privateBytes, publicBytes] = await Promise.all([
    needPrivate ? loadThumbnail("private") : undefined,
    needPublic ? loadThumbnail("public") : undefined,
  ]);
  if (generation !== ownPhotoGeneration || session.phase !== "signed_in" || session.status?.account?.id !== account
      || before[0] !== ownImages.private || before[1] !== ownImages.public) return;
  session.ownPrivateMissing = !status.private && !status.pending;
  let pending = !!status.pending;
  if (!status.private) {
    setOwnImage("private", null);
    ownPrivateKey = null;
  } else if (privateBytes) {
    setOwnImage("private", { bytes: new Uint8Array(privateBytes), ai: false, sizes: status.sizes?.private ?? 2 });
    ownPrivateKey = privateKey;
  } else if (privateBytes === null) {
    setOwnImage("private", null);
    ownPrivateKey = null;
    pending = true;
  }
  if (!status.public) {
    setOwnImage("public", null);
    ownPublicVersion = null;
  } else if (publicBytes) {
    setOwnImage("public", { bytes: new Uint8Array(publicBytes), ai: !!status.public.ai, sizes: status.sizes?.public ?? 2 });
    ownPublicVersion = publicVersion;
  }
  if (before[0] !== ownImages.private || before[1] !== ownImages.public) saveOwnPhotos(account);
  ownPrivatePending = pending;
  applyOwnAvatar();
  if (ownRetry) clearTimeout(ownRetry);
  ownRetry = undefined;
  if (pending) ownRetry = setTimeout(() => void refreshOwnImages().catch(() => {}), pendingRetryMs(ownRetryAttempt++));
  else ownRetryAttempt = 0;
}
/** Own pictures and backgrounds again when due (`after` ms since the last check). */
function refreshOwnMediaIfDue(after = OWN_IMAGE_MS) {
  if (session.phase !== "signed_in" || Date.now() - lastOwnImagePoll < after) return;
  void refreshOwnImages().catch(() => {});
  void refreshOwnBackgrounds().catch(() => {});
}
function schedulePeerRetry(anyPending: boolean) {
  if (peerRetry) clearTimeout(peerRetry);
  peerRetry = undefined;
  if (!anyPending) {
    peerRetryAttempt = 0;
    return;
  }
  peerRetry = setTimeout(() => void refreshPeerImages(), pendingRetryMs(peerRetryAttempt++));
}
let peerImageAgain = false;
/**
 * Shown pictures of real accounts: each refresh asks for the image status (cheap) and fetches
 * a thumb only when it changed; a connection's private thumb is fetched again after a while
 * (a new one arrives with their peer card, which the status doesn't version).
 */
/** The picture someone without an account shares, opened on this device (guest-picture.ts). */
async function guestPictureUrl(id: string): Promise<string | null> {
  const { shared } = await core<{ shared?: SharedProfile }>("private_profile_refresh", { peer_id: id }).catch((error: Error) => {
    if (/private_profile_missing/.test(error.message)) return { shared: undefined };
    throw error;
  });
  const photo = shared && sharedToDraft(shared).photo;
  return photo ? URL.createObjectURL(photo) : null;
}
function refreshPeerImages(): Promise<void> {
  if (session.phase !== "signed_in" && !session.status?.guest_online) return Promise.resolve();
  if (peerImageRefresh) {
    peerImageAgain = true;
    return peerImageRefresh;
  }
  const generation = peerImageGeneration;
  const refresh = (async () => {
    let anyPending = false;
    for (const person of [...demo.people]) {
      if (!person.id.startsWith(AUTHOR_PREFIX)) continue;
      const id = person.id.slice(AUTHOR_PREFIX.length);
      const known = peerImages.get(id);
      try {
        const status = await core<ImageStatus>("profile_image_status", { person: id });
        if (generation !== peerImageGeneration) return;
        if (notConnected(id)) status.private = status.pending = false;
        // Their newer private picture is on its way: loading, never their public one.
        const pending = !status.private && !!status.pending;
        // Without an account there is no picture on the server: it is in their encrypted private profile.
        const guestPicture = !status.private && !pending && !status.public && !!person.guest && !!connectedIds && !notConnected(id);
        const kind: ProfileImageKind | null = status.private || guestPicture ? "private" : pending ? null : status.public ? "public" : null;
        const version = kind === "private" ? status.private_revision ?? privateImageVersions[id] : status.public?.version;
        const key = pending ? "pending" : `${kind}:${version ?? ""}`;
        let entry = known;
        if (!known || known.key !== key || known.loading || (kind === "private" && !version && Date.now() - known.at > PEER_IMAGE_MS)) {
          // A failed download must stay retryable. The old picture is still valid only
          // while the server and encrypted peer card report the same revision.
          let url: string | null = null;
          if (kind) {
            try { url = guestPicture ? await guestPictureUrl(id) : await imageUrl(id, kind); }
            catch {
              if (known?.key === key && !known.loading) continue;
              if (guestPicture) {
                // The key comes with their card: just connected, ask again soon; later with the usual round.
                if (Date.now() - Date.parse(person.connectedAt ?? "") < 10 * 60_000) anyPending = true;
                continue;
              }
            }
          }
          if (generation !== peerImageGeneration) {
            if (url) URL.revokeObjectURL(url);
            return;
          }
          if (kind === "private" && notConnected(id)) {
            // Removed while it loaded: the round this starts brings the public one.
            if (url) URL.revokeObjectURL(url);
            peerImageAgain = true;
            continue;
          }
          if (known?.url) {
            URL.revokeObjectURL(known.url);
            dropSized(known.url);
          }
          // A private picture that didn't download is loading too (asked again soon).
          const loading = pending || (kind === "private" && !url && !guestPicture);
          entry = { key, url, ai: kind === "public" && !!status.public?.ai, at: Date.now(), kind, loading };
          if (kind === "public" && !url) peerImages.delete(id);
          else peerImages.set(id, entry);
        }
        if (entry?.loading) anyPending = true;
        const current = demo.people.find((p) => p.id === person.id);
        if (!current || !entry) continue;
        // No photo (or it was removed): "" shows their generated avatar again.
        const avatar = entry.loading ? LOADING_AVATAR : entry.url ?? "";
        const cachedAvatar = cachedFeedAvatars.get(id);
        if (cachedAvatar) {
          URL.revokeObjectURL(cachedAvatar);
          cachedFeedAvatars.delete(id);
        }
        if (current.avatar !== avatar) current.avatar = avatar;
        const ai = !!entry.url && entry.ai;
        if (!!current.avatarAi !== ai) current.avatarAi = ai;
        // The badge belongs to the private photo: only while that photo is what we show.
        const v = kind === "private" && entry.url && status.verified ? status.verified : null;
        if (v && (current.verified?.at !== v.verified_at || current.verified?.expires !== v.expires_at)) current.verified = { at: v.verified_at, expires: v.expires_at };
        else if (!v && current.verified) delete current.verified;
      } catch {
        // Not reachable now: keep what is shown and try again on a later refresh.
        if (peerImages.get(id)?.loading) anyPending = true;
      }
    }
    schedulePeerRetry(anyPending);
  })().finally(() => {
    if (peerImageRefresh !== refresh) return;
    saveFeedSoon();
    peerImageRefresh = undefined;
    if (peerImageAgain) {
      peerImageAgain = false;
      void refreshPeerImages();
    }
  });
  peerImageRefresh = refresh;
  return refresh;
}
function forgetProfileImages() {
  ownPhotoGeneration += 1;
  ownPhotoOpening = ownPhotoRefresh = undefined;
  peerImageGeneration += 1;
  peerImageRefresh = undefined;
  peerImageAgain = false;
  connectedIds = undefined;
  cardNames = { names: {} };
  heldAvatars.clear();
  knownNames.clear();
  forgetBackgrounds();
  for (const kind of ["private", "public"] as const) setOwnImage(kind, null);
  for (const { url } of peerImages.values()) if (url) URL.revokeObjectURL(url);
  peerImages.clear();
  for (const url of cachedFeedAvatars.values()) URL.revokeObjectURL(url);
  cachedFeedAvatars.clear();
  for (const url of sizedImages.values()) void url.then((u) => u && URL.revokeObjectURL(u));
  sizedImages.clear();
  privateImageVersions = {};
  lastPeerImagePoll = 0;
  lastOwnImagePoll = 0;
  ownPrivatePending = false;
  session.ownPrivateMissing = false;
  ownPrivateKey = null;
  ownPublicVersion = null;
  for (const t of [ownRetry, peerRetry]) if (t) clearTimeout(t);
  ownRetry = peerRetry = undefined;
  ownRetryAttempt = peerRetryAttempt = 0;
  delete demo.me.avatarAi;
  delete demo.me.publicAvatar;
  delete demo.me.publicAvatarAi;
}
function base64(blob: Blob) {
  return new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result).split(",")[1] ?? "");
    reader.onerror = () => reject(new Error("image_variants_mismatch"));
    reader.readAsDataURL(blob);
  });
}
async function sha256Hex(bytes: ArrayBuffer) {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
const profileImages: NonNullable<Backend["profileImages"]> = {
  available: () => session.phase === "signed_in",
  current: (kind) => ownImages[kind],
  async confirmation(person) {
    const meta = await core<{ confirmation?: import("./types").PhotoConfirmation | null }>(
      "profile_image_status", { person: person === "me" ? person : person.replace(/^acct:/, "") },
    );
    return meta.confirmation ?? null;
  },
  async confirmPhoto(person, check, answer) {
    await core("profile_photo_confirm", { person: person.replace(/^acct:/, ""), check_id: check, answer });
  },
  async photoQuestions() {
    const value = await core<{ questions?: import("../photo-questions").OfferedQuestion[] }>("photo_questions", {});
    return value.questions ?? [];
  },
  async set(kind, { small, medium, large, aiProvenance }, options) {
    if (session.phase !== "signed_in") throw new Error("403: account_required");
    const generation = ownPhotoGeneration;
    const account = session.status?.account?.id;
    const smallBytes = await small.arrayBuffer();
    const privateKey = kind === "private" ? await sha256Hex(smallBytes) : null;
    if (kind === "private") {
      const { checkPrivatePhoto } = await import("../private-photo/check");
      await checkPrivatePhoto(large);
    }
    const r = await core<{ kind: string; ai?: boolean; version?: number; verification?: PictureVerification }>(
      kind === "private" ? "private_profile_image_set_checked" : "profile_image_set",
      { kind, small: await base64(small), medium: await base64(medium), ai_provenance: aiProvenance, ...(options?.samePicture ? { same_picture: true } : {}) },
      await large.arrayBuffer());
    if (generation !== ownPhotoGeneration || session.status?.account?.id !== account) throw new Error("403: account_required");
    const url = setOwnImage(kind, { bytes: new Uint8Array(smallBytes), ai: kind === "public" && !!r.ai, sizes: 3 });
    if (kind === "private") {
      session.ownPrivateMissing = false;
      ownPrivatePending = false;
      ownPrivateKey = privateKey;
    } else ownPublicVersion = r.version ?? null;
    // The bigger sizes are on this device already: no download for the profile circle or full screen.
    sizedImages.set(`me|${url}|medium`, Promise.resolve(URL.createObjectURL(medium)));
    sizedImages.set(`me|${url}|large`, Promise.resolve(URL.createObjectURL(large)));
    applyOwnAvatar();
    saveOwnPhotos(session.status?.account?.id);
    // The badge follows the picture only when it was the same file or clearly the same person.
    return { ai: kind === "public" && !!r.ai, verification: r.verification };
  },
  async remove(kind) {
    const generation = ownPhotoGeneration;
    await core("profile_image_remove", { kind });
    if (generation !== ownPhotoGeneration) return;
    setOwnImage(kind, null);
    if (kind === "private") {
      ownPrivatePending = false;
      ownPrivateKey = null;
    } else ownPublicVersion = null;
    applyOwnAvatar();
    saveOwnPhotos(session.status?.account?.id);
  },
  sized(person, shown, size) {
    const key = `${person}|${shown}|${size}`;
    const cached = sizedImages.get(key);
    if (cached) return cached;
    let target: { person: string; kind: ProfileImageKind } | null = null;
    if (person === "me") {
      const kind = (["private", "public"] as const).find((k) => ownImages[k]?.url === shown);
      if (kind) target = { person: "me", kind };
    } else if (person.startsWith(AUTHOR_PREFIX)) {
      const id = person.slice(AUTHOR_PREFIX.length);
      const entry = peerImages.get(id);
      if (entry?.url === shown && entry.kind && !(entry.kind === "private" && notConnected(id))) target = { person: id, kind: entry.kind };
    }
    // Not the picture shown now (replaced meanwhile) or not a real account's picture.
    if (!target) return Promise.resolve(null);
    const loading = imageUrl(target.person, target.kind, size).catch(() => {
      sizedImages.delete(key);
      return null;
    });
    sizedImages.set(key, loading);
    return loading;
  },
};

// ---- profile picture likes and history (docs/specs/profile-picture-history.md) ---------------

type CorePicture = {
  id: string; kind: "public" | "private"; current: boolean; encrypted?: boolean; sizes: number; ai: boolean;
  set_at: number; retired_at?: number | null; likes: number; liked: boolean; visibility?: PictureVisibility;
};
/** A person id ("me", "acct:<id>") as the core names it; null for demo people. */
function corePersonOf(id: string): string | null {
  if (id === "me") return "me";
  return id.startsWith(AUTHOR_PREFIX) ? id.slice(AUTHOR_PREFIX.length) : null;
}
function wirePictureReply(reply: PictureReply) {
  const owner = reply.owner === "me" ? session.status?.account?.id ?? "" : reply.owner.slice(AUTHOR_PREFIX.length);
  return { owner, picture: reply.picture };
}
const fromCorePicture = (p: CorePicture): ProfilePicture => ({
  id: p.id, kind: p.kind, current: p.current, setAt: p.set_at, ...(p.retired_at ? { retiredAt: p.retired_at } : {}),
  likes: p.likes, liked: p.liked, ...(p.visibility ? { visibility: p.visibility } : {}), ai: p.ai, sizes: p.sizes,
});
/** Past pictures don't change: their large image is loaded once (by id). */
const pastPictureUrls = new Map<string, { owner?: string; url: Promise<string | null> }>();
const withCore = () => session.phase === "signed_in" || !!session.status?.guest_online;
const sendsFiles = () => session.phase === "signed_in" || (withCore() && sendsFilesAsGuest());
const profilePictures: NonNullable<Backend["profilePictures"]> = {
  async list(id) {
    const person = corePersonOf(id);
    if (!person) return [];
    if (withCore()) {
      const r = await core<{ pictures: CorePicture[] }>("profile_pictures", { person });
      return r.pictures.filter((p) => p.kind !== "private" || person === "me" || !notConnected(person)).map(fromCorePicture);
    }
    // Signed out (public profile, share link): only what everyone may see, straight from the server.
    if (person === "me") return [];
    const response = await fetch(`${API_URL}/people/${encodeURIComponent(person)}/profile-pictures`);
    if (!response.ok) return [];
    const r = await response.json() as { pictures: CorePicture[] };
    return r.pictures.filter((p) => !p.encrypted).map(fromCorePicture);
  },
  image(id, picture, size) {
    const person = corePersonOf(id);
    if (!person || (picture.kind === "private" && person !== "me" && notConnected(person))) return Promise.resolve(null);
    const load = async () => {
      const bytes = withCore()
        ? await core<ArrayBuffer>("profile_image", { person, kind: `picture:${picture.id}`, size })
        : await fetch(`${API_URL}/profile-pictures/${encodeURIComponent(picture.id)}/image?size=${size}`).then((r) => {
          if (!r.ok) throw new Error(`${r.status}: profile_picture_unavailable`);
          return r.arrayBuffer();
        });
      return URL.createObjectURL(new Blob([bytes], { type: "image/jpeg" }));
    };
    if (picture.current) return load().catch(() => null);
    const cached = pastPictureUrls.get(picture.id);
    if (cached) return cached.url;
    const loading = load().catch(() => {
      pastPictureUrls.delete(picture.id);
      return null;
    });
    pastPictureUrls.set(picture.id, { url: loading, ...(picture.kind === "private" && person !== "me" ? { owner: person } : {}) });
    return loading;
  },
  async like(id, liked) {
    await core("profile_picture_like", { id, liked });
  },
  async likes(id) {
    const r = await core<{ likes: { account_id: string; username: string; at: number }[] }>("profile_picture_likes", { id });
    return r.likes.map((l) => {
      const pid = personId(l.account_id);
      const known = demo.people.find((p) => p.id === pid);
      return { personId: pid, name: known?.name ?? l.username, handle: l.username, at: l.at };
    });
  },
  async setVisibility(id, visibility) {
    await core("profile_picture_visibility", { id, visibility });
  },
  async remove(id) {
    await core("profile_picture_delete", { id });
    const url = pastPictureUrls.get(id)?.url;
    pastPictureUrls.delete(id);
    void url?.then((u) => u && URL.revokeObjectURL(u));
  },
};
type FeedPage = { posts: CorePost[]; pinned_posts?: CorePost[]; next_cursor: number | null };

async function publicCatalog<T>(path: string): Promise<T> {
  const response = await fetch(`${API_URL}/public/${path}`);
  if (!response.ok) throw new Error(t("errors.publicListingsUnavailable"));
  return response.json() as Promise<T>;
}
const STATUSES = new Set(["published", "pending_moderation", "held", "blocked", "restricted", "removed", "awaiting_paid_answer"]);
// ---- offline (docs/specs/offline.md): the newest feed, events and spaces sealed on this device ----
/** The core's rows behind what Posts, Events and Spaces show (the sealed feed keeps the newest). */
let feedRows: CorePost[] | undefined;
let eventRows: CoreItemView[] = [];
let spaceRows: SpaceRow[] = [];
/** Post and event media: from this device first (offline), and what the core decrypts is kept for the next save. */
let feedOpening: Promise<void> | undefined;
const feedMediaLoader = (id: string, version: string, items: NonNullable<CorePost["media"]>) =>
  cachedMediaLoader(id, version, (index) => items.some((item) => item.index === index && item.mime.startsWith("image/") && !item.document),
    async (index, part) => {
      const bytes = await core<ArrayBuffer>("post_media", { post: id, index, part });
      saveFeedSoon();
      return bytes;
    });
function loadFeedMedia(id: string, version: string, items: NonNullable<CorePost["media"]>) {
  const load = feedMediaLoader(id, version, items);
  return async (...args: Parameters<typeof load>) => {
    await feedOpening;
    return load(...args);
  };
}
function saveFeedSoon() {
  scheduleFeedSave(async () => {
    const account = session.status?.account?.id;
    if (session.phase !== "signed_in" || !account || !navigator.onLine || !feedRows) return null;
    const snapshot = makeFeedSnapshot(account, feedRows, eventRows, spaceRows);
    const authors = new Set(snapshot.posts.map((post) => post.author_id));
    const avatars: NonNullable<FeedSnapshot["avatars"]> = {};
    for (const id of authors) {
      const person = demo.people.find((person) => person.id === personId(id));
      const avatar = person?.avatar;
      const bytes = await thumbnail(avatar);
      if (!bytes || bytes.byteLength > FEED_AVATAR_LIMIT) continue;
      const peer = peerImages.get(id);
      if (person?.avatar !== avatar) continue;
      const key = peer?.url === avatar ? peer?.key : undefined;
      // One that may be a private photo is saved for connections only.
      if (!key?.startsWith("public:") && avatar?.startsWith("blob:") && notConnected(id)) continue;
      avatars[id] = { bytes, ai: !!person?.avatarAi, key };
    }
    return session.phase === "signed_in" && session.status?.account?.id === account ? { ...snapshot, avatars } : null;
  });
}
/**
 * Saved photos (post authors, the chat list) that are, or may be, private: shown once the connections
 * answered or without a network, because someone may have been removed while the app was closed.
 */
const heldAvatars = new Map<string, NonNullable<FeedSnapshot["avatars"]>[string]>();
/**
 * Private names as last heard, and those of the saved chat list, which may be private. Kept because the
 * core forgets the name of a deleted account while the page still shows it.
 */
const knownNames = new Map<string, string>();
function showHeldAvatars() {
  for (const [id, picture] of heldAvatars) {
    heldAvatars.delete(id);
    if (!isBlocked(personId(id))) showSavedAvatar(id, picture);
  }
}
function showSavedAvatar(id: string, picture: NonNullable<FeedSnapshot["avatars"]>[string]) {
  const person = demo.people.find((person) => person.id === personId(id));
  if (!person || (person.avatar && person.avatar !== LOADING_AVATAR) || peerImages.get(id)?.url) return;
  const url = blobUrl(picture.bytes);
  const [kind, version] = picture.key?.split(":") ?? [];
  if (version && (kind === "public" || kind === "private")) {
    peerImages.set(id, { key: picture.key!, url, ai: picture.ai, at: 0, kind });
  } else {
    cachedFeedAvatars.set(id, url);
  }
  person.avatar = url;
  person.avatarAi = picture.ai;
}
/** The core opened this account: the feed of the last visit, while the network answers (or offline). */
async function restoreFeedCache(account: string) {
  const snapshot = await loadFeed() as FeedSnapshot<CorePost, CoreItemView, SpaceRow> | null;
  if (session.status?.account?.id !== account || session.phase !== "signed_in") return;
  if (!snapshot) return;
  if (snapshot.account !== account) return void clearFeed();
  restoreFeedMedia(snapshot);
  if (!feedRows) {
    feedRows = snapshot.posts;
    demo.posts = snapshot.posts.map(toPost).filter((p): p is Post => !!p);
    for (const id of new Set(snapshot.posts.map((post) => post.author_id))) {
      const picture = snapshot.avatars?.[id];
      const person = demo.people.find((person) => person.id === personId(id));
      if (!person || (person.avatar && person.avatar !== LOADING_AVATAR) || !picture || picture.bytes.byteLength > FEED_AVATAR_LIMIT) continue;
      if (picture.key?.startsWith("public:") || person.id === "me") showSavedAvatar(id, picture);
      else {
        heldAvatars.set(id, picture);
        person.avatar = LOADING_AVATAR;
      }
    }
    if (connectedIds) {
      dropFormerConnections();
      showHeldAvatars();
    }
  }
  if (!eventRows.length) {
    eventRows = snapshot.events;
    demo.events = snapshot.events.map(toEvent).filter((e): e is EventItem => !!e);
  }
  if (!spaceRows.length) {
    spaceRows = snapshot.spaces;
    demo.spaces = snapshot.spaces.map(toSpace);
  }
}

function toPost(p: CorePost): Post | null {
  if (p.body_access !== "available" || typeof p.text !== "string") return null;
  // People you blocked (lib/blocks.ts) are left out everywhere.
  if (isBlocked(personId(p.author_id))) return null;
  if (p.media?.length) registerRemoteMedia(p.id, p.media, loadFeedMedia(p.id, `${p.visibility ?? "private"}-${p.audience_kind ?? "met"}-${p.revision ?? 0}`, p.media));
  const status = p.status && STATUSES.has(p.status) && p.status !== "published" ? p.status as PostStatus : undefined;
  const authorId = rememberPerson({ id: p.author_id, username: p.author, signing_public_key: p.author_key });
  const location: PostLocation | undefined = p.location
    ? { precision: p.location.precision, label: p.location.label, latitude: p.location.lat_e6 / 1e6, longitude: p.location.lon_e6 / 1e6 }
    : undefined;
  // AI labels name media item indexes; the UI counts attachments by position.
  const aiIndexes = new Set((p.labels ?? []).filter((label) => label?.ai).map((label) => label.index));
  const aiMedia = p.media?.length
    ? p.media.flatMap((item, position) => aiIndexes.has(item.index) ? [position] : [])
    : [...aiIndexes].sort((a, b) => a - b);
  return {
    id: p.id,
    authorId,
    text: p.text,
    time: new Date(p.created_at).toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }),
    audience: p.visibility === "public" ? "public" : p.audience_kind ?? "met",
    createdAt: p.created_at,
    liked: p.liked ?? false,
    likes: p.likes ?? 0,
    comments: [],
    ...(location ? { location } : {}),
    ...(aiMedia.length ? { ai: true, aiMedia } : {}),
    ...(status ? { status, moderationReason: p.moderation?.reason || undefined } : {}),
    ...(p.moderation?.statement ? { statement: p.moderation.statement } : {}),
    ...(p.appeal ? { appeal: p.appeal } : {}),
    ...(p.shared_by_link ? { sharedByLink: true } : {}),
    ...(p.crossposts?.length ? { crossposts: p.crossposts } : {}),
    ...(p.crosspost_links?.length ? { crosspostLinks: p.crosspost_links } : {}),
    ...(p.revision ? { revision: p.revision } : {}),
    ...(p.edited_at ? { editedAt: p.edited_at } : {}),
    ...(p.poll ? { poll: p.poll } : {}),
    ...(p.profile_pinned_at ? { profilePinnedAt: p.profile_pinned_at } : {}),
    ...(p.paid_partnership ? { paidPartnership: true } : {}),
  };
}
/** `report` answers for a post or comment (`report_post_as` in the core). */
type CoreReportAnswer = ReportAnswer & { status?: string };
/** Posts hidden or removed since sign-in: an answer that was already on its way doesn't bring them back. */
const gonePosts = new Set<string>();
/**
 * Hidden by this account, or removed after its report: out of the posts saved on this device too, else
 * a reload (or being offline) shows it again. The card itself leaves when the sheet closes.
 */
function forgetSavedPost(id: string) {
  gonePosts.add(id);
  if (!feedRows) return;
  feedRows = feedRows.filter((row) => row.id !== id);
  saveFeedSoon();
}
/** A reported (or hidden) post or comment leaves this account's lists. */
function dropReported(id: string, parent?: string) {
  if (!parent) demo.posts = demo.posts.filter((entry) => entry.id !== id);
  else {
    const post = demo.posts.find((entry) => entry.id === parent);
    if (post) post.comments = post.comments.filter((comment) => comment.id !== id);
  }
}
/** The category each reported item was reported with (to hide it later with the same answer). */
function registerItemMedia(view: CoreItemView) {
  if (view.media?.length) registerRemoteMedia(view.id, view.media, loadFeedMedia(view.id, JSON.stringify(view.media), view.media));
}
type SpaceRow = {
  id: string; title: string; category: string; description: string; address: string | null;
  hours: string | null; city: string | null; latitude: number | null; longitude: number | null; saved: boolean; saves: number; interests?: string[];
  listing_source?: ListingSource | null; website?: string | null; own?: boolean; kind?: "community" | "venue";
  photos?: SpacePhoto[];
  meeting_places?: { id: string; address: string; city: string | null; latitude: number | null; longitude: number | null }[];
};
function toSpace(space: SpaceRow): SpaceItem {
  return {
    id: space.id, kind: space.kind, title: space.title, category: space.category, description: space.description, saved: space.saved, live: true, own: space.own,
    address: space.address ?? "", hours: space.hours ?? "", city: space.city ?? undefined,
    latitude: space.latitude ?? undefined, longitude: space.longitude ?? undefined,
    distance: space.city ?? "", rating: `${space.saves} saved`, image: "", visitors: [], x: 0, y: 0,
    interests: fromWire({ ids: space.interests }),
    listingSource: space.listing_source ?? undefined,
    website: space.website ?? undefined,
    photos: space.photos,
    meetingPlaces: space.meeting_places?.map(({ id, address, city, latitude, longitude }) => ({
      id, address, city: city ?? undefined, latitude: latitude ?? undefined, longitude: longitude ?? undefined,
    })),
  };
}

let spaceCatalogVersion = 0;

function rememberSpace(row: SpaceRow): SpaceItem {
  const space = toSpace(row);
  ++spaceCatalogVersion;
  spaceRows = [row, ...spaceRows.filter((item) => item.id !== row.id)];
  demo.spaces = [space, ...demo.spaces.filter((item) => item.id !== space.id)];
  saveFeedSoon();
  return space;
}

function toEvent(view: CoreItemView): EventItem | null {
  registerItemMedia(view);
  const host = !view.listing_source && view.author_id
    ? rememberPerson({ id: view.author_id, username: view.author ?? "", signing_public_key: view.author_key })
    : undefined;
  // Connections going: the same person entries as everywhere else (names from their cards).
  const event = toEventItem(view, session.status?.account?.id, (id, username) => ({ id: rememberPerson({ id, username }), name: displayName(id, username) }), host);
  if (event && view.card_cover) event.image = `${API_URL}/public/posts/${encodeURIComponent(event.id)}/media/0/${view.card_cover}`;
  return event;
}
/** A project view from the core → the card/page entry (kept for the project page). */
function rememberProject(view: CoreItemView): Project | null {
  if (!view?.author_id || (view.kind && view.kind !== "project")) return null;
  registerItemMedia(view);
  const project = toProject(view, session.status?.account?.id, personId(view.author_id));
  if (project) itemProjects.set(project.id, project);
  return project;
}
/** The private marks in the encrypted preferences: joined listings, interested events, who sees them. */
type MarkedPreferences = { joined_listings?: string[]; event_marks?: string[]; event_audience?: string };
function applyAudience(value: string | undefined) {
  demo.eventAudience = value === "nobody" || value === "close" ? value : "met";
  return demo.eventAudience;
}
function applyMarked(settings: MarkedPreferences) {
  applyJoined(settings.joined_listings ?? [], interestedIds(settings.event_marks));
  applyAudience(settings.event_audience);
  demo.events = [...demo.events];
}
/** The marks received in peers' sealed cards: who is going to or interested in what. */
function applyPeerEventMarks(received: Record<string, { i: string; s: "g" | "i" }[]>) {
  const next: Record<string, { i: string; s: "g" | "i" }[]> = {};
  for (const [peer, marks] of Object.entries(received)) next[personId(peer)] = marks;
  if (JSON.stringify(next) !== JSON.stringify(demo.peerEventMarks ?? {})) demo.peerEventMarks = next;
}
/** Running space check-ins received in peers' sealed cards; People shows those at saved spaces. */
function applyPeerSpaceCheckins(received: Record<string, PeerSpaceCheckin>) {
  const next: Record<string, PeerSpaceCheckin> = {};
  for (const [peer, entry] of Object.entries(received)) next[personId(peer)] = entry;
  if (JSON.stringify(next) !== JSON.stringify(demo.peerSpaceCheckins ?? {})) demo.peerSpaceCheckins = next;
}
type CoreSpaceCheckin = { s: string; u: number; a: CheckinAudience; n: boolean };
const fromCoreSpaceCheckin = (c: CoreSpaceCheckin): SpaceCheckin => ({ spaceId: c.s, until: c.u, audience: c.a, notify: c.n });
/** A new RSVP state from the server onto the shown event; an answer that changes who sees the
 * address (a sign-up, leaving) reloads the event so the place matches. */
interface CoreJoining { who: EventJoining["who"]; waiting: number; rush_until: string | null }
const toJoining = (j: CoreJoining): EventJoining => ({ who: j.who, waiting: j.waiting, rushUntil: j.rush_until });
async function applyRsvp(id: string, rsvp: CoreItemView["rsvp"]) {
  const event = demo.events.find((entry) => entry.id === id);
  if (!event || !rsvp) return;
  event.rsvp = {
    going: rsvp.going, interested: rsvp.interested, mine: rsvp.mine, approval: rsvp.may_ask_again ? null : rsvp.approval ?? null, pending: rsvp.pending ?? 0,
    connectionsGoing: rsvp.connections_going.map((p) => ({ id: rememberPerson({ id: p.id, username: p.username }), name: displayName(p.id, p.username) })),
  };
  event.going = rsvp.mine === "going" && rsvp.approval !== "pending" && rsvp.approval !== "declined";
  demo.events = [...demo.events];
  if (event.body?.place?.visibility === "attendees" && !event.own) {
    const fresh = toEvent(await core<CoreItemView>("event_get", { id }));
    if (fresh) demo.events = demo.events.map((entry) => (entry.id === id ? fresh : entry));
  }
}
/** A guest's own answers: the public list doesn't carry them, so the few joined events are read one by one. */
async function showGuestJoins() {
  const { events } = guestJoins();
  if (!events.length || session.phase !== "guest") return;
  const views = await Promise.all(events.map((id) => core<CoreItemView>("event_get", { id }).catch(() => null)));
  const joined = views.flatMap((view) => (view && toEvent(view)) ?? []);
  const fresh = new Map(joined.map((event) => [event.id, event]));
  demo.events = [...demo.events.map((event) => fresh.get(event.id) ?? event), ...joined.filter(({ id }) => !demo.events.some((event) => event.id === id))];
}
/** Joined from a public calendar before the account: into the account's encrypted list, once. */
async function keepGuestJoins() {
  const { listings, events } = guestJoins();
  if (!listings.length && !events.length) return;
  for (const id of listings) applyMarked(await core<MarkedPreferences>("listing_join", { id, joined: true }));
  forgetGuestJoins();
}
/** Create or edit an event or project: media upload first (usually done already), then the core. */
async function saveItem(kind: "event" | "project", { body, audience, invitees, media, id }: ItemSave<object>, progress?: (progress: PublishProgress) => void): Promise<PublishResult> {
  const fresh = media.filter((m): m is PreparedPostMedia => !("keep" in m));
  const handles = await uploads.ready(fresh, progress);
  progress?.(audience === "public" ? { stage: "checking" } : { stage: "sending" });
  let next = 0;
  const refs = media.map((m) => ("keep" in m ? { keep: m.keep } : handles[next++]));
  const invited = (invitees ?? []).map((p) => (p.startsWith(AUTHOR_PREFIX) ? p.slice(AUTHOR_PREFIX.length) : p));
  const result = await core<{ id: string; status?: string; moderation?: PostModeration }>(id ? "item_update" : "item_create",
    { kind, item: body, audience, invitees: invited, media: refs, ...(id ? { id } : {}) });
  uploads.consumed(fresh.map(({ id: mediaId }) => mediaId));
  const status = (result.status as PublishResult["status"]) ?? "published";
  if (status === "blocked") for (const item of fresh) uploads.add(item);
  if (id) forgetRemoteMedia(id);
  return { id: result.id, status, reason: result.moderation?.reason, moderation: result.moderation };
}
let feedRevision = 0;

/** Composer attachments upload in the background while the post is still being written. */
const uploads = createMediaUploads(core, () => session.phase === "signed_in");
/** The account's synced, end-to-end encrypted drafts (docs/specs/posting.md "Drafts"). */
const syncedDrafts = createSyncedDrafts(core, uploads);

export async function refreshFeed() {
  const revision = ++feedRevision;
  const page = await core<FeedPage>("feed_page", { limit: 30 });
  if (revision !== feedRevision) return;
  page.posts = page.posts.filter((row) => !gonePosts.has(row.id));
  feedRows = page.posts;
  saveFeedSoon();
  const existing = new Map(demo.posts.map((post) => [post.id, post]));
  const knownPeople = demo.people.length;
  demo.posts = page.posts.map(toPost).filter((p): p is Post => !!p);
  if (demo.people.length > knownPeople) void refreshPeerImages();
  for (const post of demo.posts) post.comments = existing.get(post.id)?.comments ?? [];
  session.feedCursor = page.next_cursor;
  // "Around you" in Posts shows upcoming events: keep them fresh with the feed.
  void realBackend.events?.refresh().catch(() => {});
}

/** `group_info` from the core: one-to-one chats have `kind: direct` and no name. */
type ChatRecord = {
  id: string; kind?: "direct" | "group"; members: CorePerson[]; name?: string | null; photo?: boolean; photo_ai?: boolean;
  community_id?: string | null; community_title?: string | null; community_moderation?: CommunityView["moderation"];
  version?: number | null; admins?: string[]; owner_id?: string; capacity?: number | null; live_state?: string;
  /** Profile link chats (docs/specs/profile-links.md). */
  link?: "received" | "sent" | null;
  /** 1:1 chats: the other person is marked as met, so you can call (lib/calls/met.ts). */
  met?: boolean | null;
};
type ChatMessage = {
  id: string; sender: string; sender_id?: string; text: string; created_at: string; attachment?: string; system?: GroupEvent | null;
  /** Disappearing messages (docs/specs/disappearing-messages.md): when it vanishes (RFC 3339). */
  expires_at?: string | null;
  /** A reply to a profile picture: its owner's account id and the picture id. */
  picture_reply?: { owner: string; picture: string } | null;
  sequence?: number; reply_to?: string; forwarded?: boolean; message_request?: boolean; edited?: boolean; edited_at?: number; deleted?: boolean; copies_differ?: boolean; pinned_at?: number;
  link_preview?: import("../types").LinkPreview | null;
  place?: import("../chat-place").ChatPlace | null;
  /** A shared post, event, space or project (core snapshot, snake_case). */
  shared?: Record<string, unknown> | null;
  /** Spaces and events named with "@" (core snapshot, snake_case). */
  mentions?: { kind: "space" | "event" | "project"; id: string; name: string; starts_at?: string; area?: string }[] | null;
  can_edit?: boolean; can_delete?: boolean; reactions?: import("../types").MessageReaction[]; media_expiry?: import("../types").MessageExpiry;
  call?: { id?: string; media: "audio" | "video"; outcome: CallRecord["outcome"]; seconds: number; caller: string; group?: boolean } | null;
  /** A call's transcript (core `call_transcript_ok`): speakers are account ids. */
  /** A call's summary (core `call_summary_ok`), made on a participant's device. */
  call_summary?: { call: string; bullets: string[]; model: import("../types").SummaryModel; again?: boolean } | null;
  message_summary?: { target: string; part: string; text: string; model: import("../types").SummaryModel; again?: boolean } | null;
  call_transcript?: { call?: string; media: "audio" | "video"; truncated?: boolean; rough?: boolean; sections: { started_at: number; seconds: number; lines: { speaker: string; at: number; text: string }[] }[] } | null;
  media?: { kind: "image" | "video" | "audio" | "file"; width?: number | null; height?: number | null; duration?: number | null; blur?: string | null; filename?: string | null; mime?: string | null; waveform?: number[] | null; pauses_removed?: boolean | null; size?: number | null; thumbnail?: boolean; pages?: number | null; summary?: string[] | null; transcript?: { text?: string; lang?: string | null; rough?: boolean } | null }[];
  sticker?: { id: string; alt: string; media?: boolean; format?: OwnMessageSticker["format"] | null; emoji?: string | null; still?: boolean; anim?: boolean; pack?: { title: string; link: string } | null } | null;
};
/** A received own-pack sticker: its artwork comes with the message (decrypted on demand). */
const ownSticker = (s: NonNullable<ChatMessage["sticker"]>): MessageSticker | undefined =>
  s.media && s.format
    ? { id: s.id, pack: "own", src: "", alt: s.alt, own: { format: s.format, emoji: s.emoji ?? "", still: !!s.still, anim: !!s.anim, pack: s.pack && typeof s.pack.link === "string" && /^https:\/\/t\.me\/addstickers\/[A-Za-z][A-Za-z0-9_]{0,63}$/.test(s.pack.link) ? { title: String(s.pack.title ?? ""), link: s.pack.link } : null } }
    : undefined;
/** A received sticker, drawn from this app's own packs by id (never from the message). */
const stickerById = (id: string) => STICKER_PACKS.flatMap((pack) => pack.stickers).find((sticker) => sticker.id === id);
/** Background uploads of chat photos and videos, one queue per chat (chat-scoped media). */
const chatUploads = new Map<string, ReturnType<typeof createMediaUploads>>();
const chatUploadsFor = (chat: string) => {
  let uploads = chatUploads.get(chat);
  if (!uploads) chatUploads.set(chat, (uploads = createMediaUploads(core, sendsFiles, chat)));
  return uploads;
};
type ChatRow = { id: string; sequence?: number; last_activity_at?: string | null; waiting_since?: string | null; join_requests?: number; post_quantum?: boolean; muted_until?: string | null; own_receipt_at?: string | null; info?: ChatRecord };
let chatRefresh: Promise<ChatRow[]> | undefined;
const loadedChats = new Set<string>();
const lastChatMaintenance = new Map<string, number>();
/** Early looks for missing devices per chat (lib/chat-enrolment.ts). */
const earlyLooks = new Map<string, number>();
/** When this device last looked at a group's invite-link join requests. */
const lastJoinPass = new Map<string, number>();
/** Group photos (object URLs) by chat, with the record version they belong to. */
const groupPhotos = new Map<string, { version: number; url: string }>();
/** Groups this browser just left: no "you're no longer in" notice for them. */
const leaving = new Set<string>();
/** Chats deleted here a moment ago (id → when): a chat list fetched before the server took the
 * deletion must not bring them back. */
const deleting = new Map<string, number>();
/** Drops the chats deleted a moment ago from a fetched list. A list without the chat means the
 * server took the deletion: from then on, the chat coming back is a new message. */
function withoutDeleting<T extends { id: string }>(chats: T[]): T[] {
  const listed = new Set(chats.map(({ id }) => id));
  for (const [id, when] of deleting) if (!listed.has(id) || Date.now() - when >= 15_000) deleting.delete(id);
  return chats.filter(({ id }) => !deleting.has(id));
}

async function groupPhoto(chat: ChatRecord): Promise<string | undefined> {
  const known = groupPhotos.get(chat.id);
  if (!chat.photo) {
    if (known) URL.revokeObjectURL(known.url);
    groupPhotos.delete(chat.id);
    return undefined;
  }
  const version = chat.version ?? 0;
  if (known?.version === version) return known.url;
  const bytes = await core<ArrayBuffer>("group_photo", { id: chat.id, size: "thumb" }).catch(() => null);
  if (!bytes) return known?.url;
  if (known) URL.revokeObjectURL(known.url);
  const url = URL.createObjectURL(new Blob([bytes], { type: "image/jpeg" }));
  groupPhotos.set(chat.id, { version, url });
  return url;
}

/** A group's photo while it isn't (re)fetched: the one shown now, if any. */
function shownGroupPhoto(chat: ChatRecord) {
  return chat.photo ? groupPhotos.get(chat.id)?.url : undefined;
}
async function applyChat(chat: ChatRecord, photo?: string | null) {
  const peers = chat.members.filter((member) => personId(member.id) !== "me");
  const personIds = peers.map(rememberPerson);
  const group: GroupMeta | undefined = chat.kind === "group"
    ? {
      // Unreadable on this device yet (still being added): the members' names stand in.
      name: chat.name ?? "",
      photo: photo === undefined ? await groupPhoto(chat) : photo ?? undefined,
      photoAi: !!chat.photo_ai,
      admins: (chat.admins ?? []).map(personId),
      creatorId: chat.owner_id ? personId(chat.owner_id) : "",
      capacity: chat.capacity ?? undefined,
      pending: chat.live_state === "device_enrollment_pending",
      // Kept apart: a group refresh must not drop the open requests (refreshJoinRequests).
      joinRequests: joinRequests.get(chat.id) ?? [],
    }
    : undefined;
  const title = group?.name || peers.map(peerName).join(", ") || "Group";
  const link = chat.kind !== "group" && (chat.link === "received" || chat.link === "sent") ? chat.link : undefined;
  const met = chat.kind !== "group" && typeof chat.met === "boolean" ? chat.met : undefined;
  const community = chat.community_id && chat.community_title ? { id: chat.community_id, title: chat.community_title, moderation: chat.community_moderation } : undefined;
  const existing = demo.conversations.find((entry) => entry.id === chat.id);
  if (existing) {
    if (JSON.stringify(existing.community) !== JSON.stringify(community)) existing.community = community;
    if (existing.link !== link) existing.link = link;
    if (existing.met !== met) existing.met = met;
    if (existing.personIds.join() !== personIds.join()) existing.personIds = personIds;
    if (existing.title !== title) existing.title = title;
    if (JSON.stringify(existing.group) !== JSON.stringify(group)) existing.group = group;
    return;
  }
  demo.conversations.push({ id: chat.id, personIds, title, unread: 0, messages: [], ...(group ? { group } : {}), ...(community ? { community } : {}), ...(link ? { link } : {}), ...(met !== undefined ? { met } : {}) });
}
const chatInfo = (id: string) => core<ChatRecord>("group_info", { id });

/** Since when each chat waits for your reply (server metadata; null when you wrote last). */
function applyWaiting(chats: { id: string; last_activity_at?: string | null; waiting_since?: string | null; post_quantum?: boolean; muted_until?: string | null }[]) {
  const local = new Map(demo.conversations.map((chat) => [chat.id, chat]));
  for (const { id, last_activity_at, waiting_since, post_quantum, muted_until } of chats) {
    const chat = local.get(id);
    // The list's order (docs/specs/chat-list.md "Order"): the server's last activity, sent or received.
    if (chat && last_activity_at && chat.lastActivityAt !== last_activity_at) chat.lastActivityAt = last_activity_at;
    // Mutes come from the server (`chat_mute`, docs/specs/push-notifications.md); a server
    // without the field leaves this device's choice alone.
    if (chat && muted_until !== undefined && (chat.mutedUntil ?? null) !== (muted_until ?? null)) chat.mutedUntil = muted_until ?? null;
    const since = waiting_since ?? null;
    if (chat && chat.waitingSince !== since) chat.waitingSince = since;
    // The encryption label (lib/encryption-label.ts) follows the core's crypto state.
    const pq = post_quantum === true || undefined;
    if (chat && chat.postQuantum !== pq) chat.postQuantum = pq;
  }
}

/**
 * The chat list with every chat's details in one core call (`chat_overview`, one request),
 * applied at once; group photos follow in list order (the visible rows first). Returns the
 * rows (sequence, join requests) for the poll (docs/specs/chat-list.md).
 */
function refreshChats(): Promise<ChatRow[]> {
  if (session.phase !== "signed_in" && !session.status?.guest_online) return Promise.resolve([]);
  chatRefresh ??= (async () => {
    const chats = withoutDeleting((await core<{ chats: ChatRow[] }>("chat_overview")).chats);
    const active = new Set(chats.map(({ id }) => id));
    const photos: ChatRecord[] = [];
    let connectionsChanged = false;
    for (const row of chats) {
      // A chat whose details the core couldn't read inline loads on its own.
      const info = row.info ?? await chatInfo(row.id).catch(() => null);
      if (!info) continue;
      await applyChat(info, shownGroupPhoto(info) ?? null);
      const peer = info.members.find((member) => personId(member.id) !== "me");
      if (peer && typeof info.met === "boolean" &&
          info.met !== !!demo.people.find((person) => person.id === personId(peer.id))?.connected) {
        connectionsChanged = true;
      }
      if (info.photo && groupPhotos.get(info.id)?.version !== (info.version ?? 0)) photos.push(info);
      else if (!info.photo && groupPhotos.has(info.id)) void groupPhoto(info);
    }
    // Removed from a group (or it closed): say so once, then drop it from the list.
    for (const chat of demo.conversations) {
      if (!active.has(chat.id) && chat.group && !leaving.delete(chat.id)) notify(t("errors.removedFromGroup", { title: chat.title }));
    }
    // Request chats (lib/request-chats.ts) live on this device until the request is accepted.
    demo.conversations = demo.conversations.filter((chat) => active.has(chat.id) || chat.request);
    applyWaiting(chats);
    if (connectionsChanged) await refreshConnections().catch(() => {});
    // A newer message than the preview shows (or none loaded yet): marked, and read below.
    const stale: [string, number][] = [];
    for (const { id, sequence = 0, own_receipt_at } of chats) {
      const chat = demo.conversations.find((entry) => entry.id === id);
      // Another of the account's devices read it: sync it to pick the position up.
      const readElsewhere = !!chat && sequence > 0 && (own_receipt_at ?? undefined) !== chat.ownReceiptAt;
      if (chat && readElsewhere) chat.ownReceiptAt = own_receipt_at ?? undefined;
      if (!chat || (sequence === (chat.listSequence ?? -1) && !readElsewhere)) continue;
      const pending = !chat.messages.length && sequence > 0 && !loadedChats.has(id);
      if (!!chat.previewPending !== pending) chat.previewPending = pending || undefined;
      stale.push([id, sequence]);
    }
    if (!chatListStatus.synced) {
      chatListStatus.synced = true;
      chatListStatus.syncMs = Math.round(performance.now());
      performance.mark("socialhub:chat-list:sync");
      console.info("[socialhub-chat-list] first sync", { ms: chatListStatus.syncMs, chats: chats.length, fromCache: chatListStatus.fromCache });
    }
    chatListStatus.fromCache = false;
    void loadGroupPhotos(photos);
    void refreshPreviews(stale);
    const ids = chats.map(({ id }) => id);
    void enrolPending(ids).then(() => maintainAll(chats));
    return chats;
  })().finally(() => { chatRefresh = undefined; });
  return chatRefresh;
}

/**
 * The last message of chats whose preview is out of date, in the list's order (the rows on
 * screen first): at most the first 12 per pass; later ones refresh when opened or polled.
 */
let previewPass: Promise<void> | undefined;
function refreshPreviews(stale: [string, number][]) {
  if (previewPass || !stale.length) return previewPass;
  const order = new Map(chatOrder().map((id, index) => [id, index]));
  const next = [...stale].sort(([a], [b]) => (order.get(a) ?? 1e9) - (order.get(b) ?? 1e9)).slice(0, 12);
  previewPass = (async () => {
    for (const [id, sequence] of next) {
      const chat = demo.conversations.find((entry) => entry.id === id);
      if (!chat) continue;
      await readChat(id).catch(() => {});
      const current = demo.conversations.find((entry) => entry.id === id);
      if (!current) continue;
      current.listSequence = sequence;
      if (current.previewPending) current.previewPending = undefined;
    }
  })().finally(() => { previewPass = undefined; });
  return previewPass;
}

/** Group photos in the list's order, so the rows on screen get theirs first. */
async function loadGroupPhotos(records: ChatRecord[]) {
  const order = new Map(chatOrder().map((id, index) => [id, index]));
  records.sort((a, b) => (order.get(a.id) ?? 1e9) - (order.get(b.id) ?? 1e9));
  for (const record of records) {
    const url = await groupPhoto(record).catch(() => undefined);
    const chat = demo.conversations.find((entry) => entry.id === record.id);
    if (chat?.group && url && chat.group.photo !== url) chat.group.photo = url;
  }
}
/** Chat ids as the list shows them: pinned first, then the latest activity (`chatListOrder`). */
function chatOrder() {
  return [...chatListOrder(demo.conversations), ...chatListOrder(demo.conversations, true)].map(({ id }) => id);
}

/**
 * Adds this account's and the other person's newly signed-in devices to every chat, not only the
 * open one, every 10 minutes per chat and sooner in a chat with new activity
 * (lib/chat-enrolment.ts). A new device can't add itself: until a device
 * already in the chat does this, it can read but not send (Marco's "Not sent · Retry", 5 Dec
 * 2026; crates/socialhub-server/tests/apple_core.rs `a_newly_signed_in_device_…`).
 */
let maintaining = false;
async function maintainAll(rows: ChatRow[]) {
  const ids = rows.map(({ id }) => id);
  if (maintaining) return;
  maintaining = true;
  try {
    await core("community_history_sync").catch(() => {});
    let added = false;
    for (const { id, last_activity_at } of rows) {
      const now = Date.now();
      const at = lastChatMaintenance.get(id);
      const due = lookDue(now, at === undefined ? undefined : { at, early: earlyLooks.get(id) ?? 0 }, last_activity_at);
      if (!due) continue;
      if (due === "early") earlyLooks.set(id, (earlyLooks.get(id) ?? 0) + 1);
      lastChatMaintenance.set(id, now);
      const result = await core<{ changed?: boolean }>("group_maintain", { id, limit: 40 }).catch(() => null);
      if (result?.changed) added = true;
    }
    // A device was just added: a new device has more key packages by the next minute, so every
    // chat is checked again then instead of in 10 minutes (Apple LiveEnrolment.swift).
    if (added) {
      const soon = Date.now() - 540_000;
      for (const id of ids) lastChatMaintenance.set(id, Math.min(lastChatMaintenance.get(id) ?? soon, soon));
    }
  } finally {
    maintaining = false;
  }
}

/**
 * This device's side (a newly signed-in or paired device): join every chat it was added to and
 * keep a free key package per chat it still waits for, so the next pass of a device already in
 * it adds it everywhere at once (Marco's watch, 6 Dec 2026; tests/device_enrolment.rs). About
 * every 20 s; a device in every chat makes no request. Waiting chats say so (`enrolling`).
 */
let lastEnrolPass = 0;
async function enrolPending(ids: string[]) {
  if (Date.now() - lastEnrolPass < 20_000) return;
  lastEnrolPass = Date.now();
  const result = await core<{ pending?: string[] }>("chats_enrol", { ids }).catch(() => null);
  if (!result) return;
  markEnrolling(ids, result.pending);
}
function markEnrolling(ids: string[], pending: string[] = []) {
  for (const chat of demo.conversations) {
    if (!ids.includes(chat.id)) continue;
    const waiting = pending.includes(chat.id) || undefined;
    if (chat.enrolling !== waiting) chat.enrolling = waiting;
  }
}

/** Core `chat_messages` rows → the chat's messages. */
function chatMessagesFrom(list: ChatMessage[], chat: Conversation): Conversation["messages"] {
  const people = new Map(demo.people.map(({ name, id }) => [name, id]));
  return list.map((message) => ({
    id: message.id,
    sequence: message.sequence,
    replyTo: message.reply_to ?? undefined,
    ...(message.picture_reply ? { pictureReply: { owner: personId(message.picture_reply.owner), picture: message.picture_reply.picture } } : {}),
    linkPreview: message.link_preview ?? undefined,
    place: message.place ?? undefined,
    ...(sharedFromWire(message.shared) ? { shared: sharedFromWire(message.shared) } : {}),
    ...(message.mentions?.length ? { mentions: message.mentions.map((m) => ({ kind: m.kind, id: m.id, name: m.name,
      ...(m.starts_at ? { startsAt: m.starts_at } : {}), ...(m.area ? { area: m.area } : {}) })) } : {}),
    forwarded: message.forwarded ?? undefined,
    messageRequest: message.message_request ?? undefined,
    edited: message.edited ?? undefined,
    editedAt: message.edited_at ?? undefined,
    deleted: message.deleted ?? undefined,
    copiesDiffer: message.copies_differ ?? undefined,
    pinnedAt: message.pinned_at ?? undefined,
    canEdit: message.can_edit ?? undefined,
    canDelete: message.can_delete ?? undefined,
    reactions: message.reactions ?? undefined,
    expiry: message.media_expiry ?? undefined,
    authorId: message.sender_id ? personId(message.sender_id) : message.sender === demo.me.name ? "me" : people.get(message.sender) ?? chat.personIds[0],
    text: message.text ?? "",
    time: new Date(message.created_at).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
    ...(message.attachment ? { attachment: message.attachment } : {}),
    ...(message.media?.length ? {
      media: message.media.map((m) => ({
        kind: m.kind, width: m.width ?? 1, height: m.height ?? 1, ...(m.duration ? { duration: m.duration } : {}),
        ...(m.blur ? { blur: m.blur } : {}), ...(m.filename ? { filename: m.filename } : {}), ...(m.mime ? { mime: m.mime } : {}),
        // Voice messages: the sender's waveform; files: their size (docs/specs/chat-files.md).
        ...(m.waveform?.length ? { waveform: m.waveform } : {}), ...(m.size ? { size: m.size } : {}),
        ...(m.pauses_removed ? { pausesRemoved: true } : {}),
        ...(m.thumbnail ? { thumbnail: true } : {}), ...(m.pages ? { pages: m.pages } : {}),
        ...(m.summary?.length ? { summary: m.summary } : {}),
        ...(m.transcript?.text ? { transcript: { text: m.transcript.text, ...(m.transcript.lang ? { lang: m.transcript.lang } : {}), ...(m.transcript.rough ? { rough: true } : {}) } } : {}),
      })),
    } : {}),
    ...(message.created_at ? { sentAt: message.created_at } : {}),
    ...(message.expires_at ? { expiresAt: message.expires_at } : {}),
    ...(message.sticker && (ownSticker(message.sticker) ?? stickerById(message.sticker.id)) ? { sticker: ownSticker(message.sticker) ?? stickerById(message.sticker.id) } : {}),
    ...(message.call ? { call: { id: message.call.id, media: message.call.media, outcome: message.call.outcome, seconds: message.call.seconds ?? 0, outgoing: message.call.caller === (session.status?.account?.id ?? cachedAccount), ...(message.call.group === true ? { group: true } : {}) } } : {}),
    ...(message.call_transcript ? {
      callTranscript: {
        media: message.call_transcript.media,
        ...(message.call_transcript.call ? { call: message.call_transcript.call } : {}),
        ...(message.call_transcript.truncated ? { truncated: true } : {}),
        ...(message.call_transcript.rough ? { rough: true } : {}),
        sections: message.call_transcript.sections.map((s) => ({
          startedAt: s.started_at, seconds: s.seconds,
          lines: s.lines.map((l) => ({ speaker: personId(l.speaker), at: l.at, text: l.text })),
        })),
      },
    } : {}),
    ...(message.call_summary ? { callSummary: { call: message.call_summary.call, bullets: message.call_summary.bullets, model: message.call_summary.model, ...(message.call_summary.again ? { again: true } : {}) } } : {}),
    ...(message.message_summary ? { messageSummary: { target: message.message_summary.target, part: message.message_summary.part,
      text: message.message_summary.text, model: message.message_summary.model, ...(message.message_summary.again ? { again: true } : {}) } } : {}),

    // Group events name people by account id; the app uses its own person ids.
    ...(message.system ? { system: { ...message.system, ids: message.system.ids?.map(personId) } } : {}),
  }));
}

/** Chats whose history this tab already showed from the encrypted journal (docs/specs/offline.md). */
const localReads = new WeakMap<Conversation, Promise<boolean>>();

// Only the primary Rust session can project the one-time attachment currently open in this tab.
let openOnceChat: string | null = null;
let readerEpoch = 0;
const epochWaiters = new Set<(epoch: number) => void>();
function setReaderEpoch(epoch: number) {
  readerEpoch = epoch;
  if (epoch) prepareReaderDirectory();
  for (const resolve of epochWaiters) resolve(epoch);
  epochWaiters.clear();
}
let pageReader: Worker | undefined;
let readerModule: WebAssembly.Module | undefined;
type DevicePage = { rows: ChatMessage[] | null; cached?: boolean };
const reads = new Map<number, (page: DevicePage) => void>();

// The QR worker (docs/specs/offline-qr.md): makes the share screen's codes from material the
// core worker sends it directly, so they never wait behind a network call in the core worker.
let qrWorker: Worker | undefined;
let qrSeq = 0;
const qrWaits = new Map<number, (codes: QrCodes | null) => void>();
type QrCodes = { token: string; refresh_in_ms: number; profile_key?: string | null; upcoming: { token: string; starts_at_ms: number; ends_at_ms: number }[] };

function openQrWorker(core: Worker) {
  qrWorker = new Worker(new URL("./qr.worker.ts", import.meta.url), { type: "module", name: "socialhub-qr" });
  qrWorker.onmessage = (event: MessageEvent<{ id: number; ok: boolean; result?: QrCodes }>) => {
    qrWaits.get(event.data.id)?.(event.data.ok ? event.data.result ?? null : null);
    qrWaits.delete(event.data.id);
  };
  qrWorker.onerror = closeQrWorker;
  if (readerModule) qrWorker.postMessage({ module: readerModule });
  const channel = new MessageChannel();
  qrWorker.postMessage({ port: channel.port2 }, [channel.port2]);
  core.postMessage({ op: "qr_port" }, [channel.port1]);
}

function closeQrWorker() {
  qrWorker?.terminate();
  qrWorker = undefined;
  for (const resolve of qrWaits.values()) resolve(null);
  qrWaits.clear();
}

function closePageReader() {
  openOnceChat = null;
  setReaderEpoch(0);
  pageReader?.terminate();
  pageReader = undefined;
  for (const resolve of reads.values()) resolve({ rows: null });
  reads.clear();
}

function ensurePageReader() {
  if (!pageReader) {
    pageReader = new Worker(new URL("./chat-page.worker.ts", import.meta.url), { type: "module", name: "socialhub-chat-pages" });
    pageReader.onmessage = (event: MessageEvent<DevicePage & { id: number }>) => {
      reads.get(event.data.id)?.(event.data);
      reads.delete(event.data.id);
    };
    pageReader.onerror = closePageReader;
    if (readerModule) pageReader.postMessage({ module: readerModule });
  }
  return pageReader;
}

function prepareReaderDirectory() {
  const account = cacheAccount() ?? cachedAccount;
  if (!account) return;
  const reader = ensurePageReader();
  if (readerEpoch) reader.postMessage({ id: 0, account, epoch: readerEpoch, apiUrl: API_URL });
}

function readPageFromDevice(account: string, query: PageQuery, epoch: number) {
  const reader = ensurePageReader();
  const id = nextId++;
  return new Promise<DevicePage>(resolve => {
    reads.set(id, resolve);
    reader.postMessage({ id, account, query, epoch, apiUrl: API_URL });
  });
}

async function localMessagePage(query: PageQuery): Promise<ChatMessage[]> {
  const account = cacheAccount() ?? cachedAccount;
  // The list can render while the writer is claiming its lease. Let that claim finish before
  // choosing the fast reader, independently of WASM compilation and journal restoration.
  const epoch = account && !readerEpoch && session.phase === "starting" && worker
    ? await new Promise<number>(resolve => epochWaiters.add(resolve)) : readerEpoch;
  if (account && epoch && openOnceChat !== query.id) {
    const { rows, cached } = await readPageFromDevice(account, query, epoch);
    // A reader that changed epoch mid-read is not "no messages": ask the core's own local read
    // below (it throws when it cannot answer, so callers never mistake a failed read for the end).
    if (rows !== null && readerEpoch === epoch && account === (cacheAccount() ?? cachedAccount)) {
      performance.mark("socialhub:chat-page:device");
      performance.mark(cached ? "socialhub:chat-page:sealed" : "socialhub:chat-page:journal");
      if (!cached && rows.length && query.limit === 40 && !query.around && !query.after && !query.before &&
          !query.pinned && query.unreadAfter === undefined && !query.unreadFromDevice && !query.related && query.search === undefined) {
        // The cold read was already delivered. Fill the next-open cache on the writer's queue.
        void core<boolean>("warm_chat_page", { id: query.id, epoch, account }).then(saved => {
          if (saved) performance.mark("socialhub:chat-page:primed");
        }).catch(() => {});
      }
      return rows;
    }
  }
  return core<ChatMessage[]>("chat_messages", { ...query, local: true });
}

/** The history this device already decrypted, without the network: at once and offline. */
function readLocalChat(id: string): Promise<boolean> {
  const chat = demo.conversations.find(entry => entry.id === id);
  if (!chat) return Promise.resolve(false);
  if (loadedChats.has(id)) return Promise.resolve(true);
  const pending = localReads.get(chat);
  if (pending) return pending;
  const read = localMessagePage({ id, limit: 40 }).then(list => {
    if (loadedChats.has(id)) return true;
    if (!list.length) return false;
    chat.hasOlder = list.length === 40;
    const sending = chat.messages.filter(message => message.upload);
    chat.messages = [...chatMessagesFrom(list, chat), ...sending];
    return true;
  }).catch(() => {
    localReads.delete(chat);
    return false;
  });
  localReads.set(chat, read);
  return read;
}

/** Enrolls new devices and reconciles group membership from time to time while the chat is open. */
async function maintainOpenChat(chat: Conversation) {
  const { id } = chat;
  const now = Date.now();
  if (now - (lastChatMaintenance.get(id) ?? 0) < 30_000) return;
  lastChatMaintenance.set(id, now);
  await core("group_maintain", { id, limit: 40 }).catch(() => {});
  // A newly signed-in device can read a direct chat but only send once it has been added
  // (Marco's "Not sent · Retry", 5 Dec 2026): the chat says so.
  if (!chat.group) {
    const state = await core<{ live_state?: string }>("chat_live_state", { id, limit: 40 }).catch(() => null);
    const enrolling = state?.live_state === "device_enrollment_pending";
    if (state && !!chat.enrolling !== enrolling) chat.enrolling = enrolling || undefined;
  }
}

async function readChat(id: string) {
  const chat = demo.conversations.find((entry) => entry.id === id);
  if (!chat) return;
  await readLocalChat(id);
  let list: ChatMessage[];
  try {
    // The messages first: adding devices takes several round trips, and a new chat always starts with that.
    const reading = core<ChatMessage[]>("chat_messages", { id, limit: 40 });
    void maintainOpenChat(chat);
    list = await reading;
    chat.hasOlder = list.length === 40;
  } catch (error) {
    // Removed from the group (or it closed): the list refresh drops it and says so once.
    if (chat.group && /^404\b/.test((error as Error).message)) {
      await refreshChats();
      return;
    }
    throw error;
  }
  chatReadAt.set(id, Date.now());
  const messages = chatMessagesFrom(list, chat);
  // Own messages still sending stay at the end until the server has them; then the server's copy
  // (same id) takes the bubble's place: no second bubble, no new element (docs/specs/chat-sending.md).
  const arrived = new Set(messages.map((message) => message.id));
  const sending = chat.messages.filter((message) => message.upload && !arrived.has(message.id));
  const known = chat.messages.filter((message) => !message.upload || arrived.has(message.id));
  if (messages.length !== known.length || messages.some((message, index) => JSON.stringify(known[index]) !== JSON.stringify(message))) {
    const knownIds = new Set(known.map(message => message.id));
    const fresh = messages.filter(message => !knownIds.has(message.id));
    chat.messages = [...messages, ...sending];
    const received = fresh.filter((message) => message.authorId !== "me" &&
      message.media?.some((item) => item.kind === "audio" && !item.transcript?.text));
    if (received.length) void import("../voice-transcripts").then(({ transcribeIncoming }) => transcribeIncoming(chat, received)).catch(() => {});
    // A rename, photo, membership or role change: refresh the group's details.
    if (chat.group && fresh.some((message) => message.system)) await applyChat(await chatInfo(id)).catch(() => {});
  }
  // Disappearing messages: the chat's setting (first load, or after a change line).
  if (!loadedChats.has(id) || messages.some((message) => message.system?.type === "timer" && !known.some((old) => old.id === message.id)))
    await readDisappearing(id, true).catch(() => {});
  loadedChats.add(id);
  await readReceipts(chat).catch(() => {});
  // The sync just opened the other person's record: their rough last seen (one-to-one only).
  if (!chat.group) await refreshLastSeen().catch(() => {});
}

/**
 * Rough last seen (docs/specs/last-seen.md): the core keeps who shows what (people met in person,
 * decayed on this device's calendar); people get `lastSeen`, nobody's while the switch is off.
 */
async function refreshLastSeen() {
  const view = await core<{ enabled: boolean; people: Record<string, string> }>("last_seen", { offset: timezoneOffset() });
  if (lastSeenState.enabled !== view.enabled) lastSeenState.enabled = view.enabled;
  const shown = new Map(Object.entries(view.people ?? {}).map(([id, value]) => [personId(id), value]));
  for (const person of demo.people) {
    const value = shown.get(person.id);
    const next = isLastSeen(value) ? value : undefined;
    if (person.lastSeen !== next) person.lastSeen = next;
  }
}
/** The app is in use: the core announces a new day to people met in person after a random delay. */
let lastSeenTick = 0;
const LAST_SEEN_TICK_MS = 5 * 60_000;
async function lastSeenActivity() {
  if (Date.now() - lastSeenTick < LAST_SEEN_TICK_MS) return;
  lastSeenTick = Date.now();
  await core("last_seen_activity", { offset: timezoneOffset() });
  await refreshLastSeen();
}

interface WireReceipts {
  known: boolean; read_receipts?: boolean; device_read_through?: number;
  setting?: { scope: "chat"; mine: boolean; chosen: boolean | null; default: boolean; peer: boolean | null } | { scope: "group"; on: boolean; can_change: boolean };
  others?: { id: string; delivered: number | null; read: number | null }[];
}

/** Delivered and read receipts (docs/specs/chat-receipts.md); the core opens the sealed records. */
async function readReceipts(chat: Conversation) {
  const wire = await core<WireReceipts>("chat_receipts", { id: chat.id });
  if (wire.device_read_through !== undefined && (chat.deviceReadThrough ?? -1) < wire.device_read_through) {
    chat.deviceReadThrough = wire.device_read_through;
    // Read on another device: only what came after that position stays unread.
    chat.unread = Math.min(chat.unread, chat.messages.filter((message) =>
      message.authorId !== "me" && (message.sequence ?? 0) > wire.device_read_through!).length);
  }
  if (!wire.known || !wire.setting) return;
  const setting = wire.setting.scope === "group"
    ? { scope: "group" as const, on: wire.setting.on, canChange: wire.setting.can_change }
    : wire.setting;
  const next: ChatReceipts = {
    readReceipts: !!wire.read_receipts, setting,
    others: (wire.others ?? []).map((o) => ({ id: personId(o.id), delivered: o.delivered, read: o.read })),
  };
  if (JSON.stringify(chat.receipts) !== JSON.stringify(next)) chat.receipts = next;
}

/** Disappearing messages (docs/specs/disappearing-messages.md): the setting from the core. */
async function readDisappearing(id: string, local = false) {
  const chat = demo.conversations.find((entry) => entry.id === id);
  if (!chat) return;
  const timer = await core<{ seconds: number; can_change: boolean }>("chat_disappearing", { chat: id, local });
  if ((chat.disappearing ?? 0) !== timer.seconds) chat.disappearing = timer.seconds || undefined;
  if (chat.disappearingCanChange !== timer.can_change) chat.disappearingCanChange = timer.can_change;
}

// ---- group chats (docs/specs/group-chats.md): the core does the MLS and the sealing ---------
const accountId = (id: string) => id.startsWith(AUTHOR_PREFIX) ? id.slice(AUTHOR_PREFIX.length) : id;
/** A group photo is checked for nudity on this device first; the core then sends only its
 * digests and the encrypted sizes (docs/specs/group-chats.md "Group photo"). */
async function photoArgs(photo: GroupPhoto | null | undefined) {
  if (!photo) return { args: {}, bytes: undefined };
  const { checkGroupPhoto } = await import("../private-photo/check");
  await checkGroupPhoto(photo.large);
  return { args: { thumb: await base64(photo.thumb) }, bytes: await photo.large.arrayBuffer() };
}
/** After a change: the group's details and its newest messages (system lines). */
async function refreshGroup(id: string) {
  await applyChat(await chatInfo(id));
  await readChat(id);
}
const realCommunities: CommunityBackend = {
  async create(details, photo) {
    const { args, bytes } = await photoArgs(photo);
    const { id, channel_id } = await core<{ id: string; channel_id: string }>(
      "community_create_with_general", { details, ...args }, bytes,
    );
    await refreshGroup(channel_id);
    return { id, channelId: channel_id };
  },
  async atSpace(space) {
    const result = await publicCatalog<{ communities: SpaceCommunity[] }>(`spaces/${encodeURIComponent(space)}/communities`);
    return result.communities;
  },
  async manageSpace(space) {
    return (await core<{ communities: SpaceCommunity[] }>("space_community_links", { space })).communities;
  },
  async approveLink(space, id) {
    await core("space_community_approve", { space, id });
  },
  async removeLink(space, id) {
    await core("community_space_link", { space, id, remove: true });
  },
  async get(id) {
    if (session.phase === "signed_in") return core<CommunityView>("community_get", { id });
    const response = await fetch(`${API_URL}/communities/${encodeURIComponent(id)}`);
    if (!response.ok) throw new Error(t("errors.publicListingsUnavailable"));
    return response.json() as Promise<CommunityView>;
  },
  async mine() {
    if (session.phase !== "signed_in") return [];
    const result = await core<{ communities: { id: string; title: string; state: string }[] }>("communities_mine");
    return result.communities.filter(community => community.state === "active");
  },
  async requests(id) {
    return (await core<{ requests: CommunityRequest[] }>("community_requests", { id })).requests;
  },
  async decide(id, request, approve) {
    await core(approve ? "community_approve" : "community_decline", { id, request });
  },
  async join(id, answers, cloud_review_version) {
    await core("community_join", { id, answers, cloud_review_version });
  },
  async setModeration(id, policy) {
    await core("community_review_policy", { id, policy });
    await refreshChats();
  },
  async acknowledgeModeration(id, version) {
    await core("community_review_acknowledge", { id, version });
    await refreshChats();
  },
  async setHidden(id, hidden) { await core("community_set_hidden", { id, hidden }); },
  async settings(id, join_mode, questions, history_policy) {
    await core("community_settings", { id, join_mode, questions, history_policy });
  },
  async createChannel(community_id, name) {
    const { id } = await core<{ id: string }>("community_channel_create", { community_id, name });
    await refreshGroup(id);
    return id;
  },
};
const realGroups: GroupBackend = {
  async checkName(name) {
    return (await core<{ name: string }>("group_name_check", { name })).name;
  },
  async create(name, personIds, photo) {
    const { args, bytes } = await photoArgs(photo);
    const { id } = await core<{ id: string }>("group_create", { name, members: personIds.map(accountId), ...args }, bytes);
    await applyChat(await chatInfo(id));
    await readChat(id).catch(() => {});
    return id;
  },
  async add(id, personIds) {
    await core("group_add", { id, members: personIds.map(accountId) });
    await refreshGroup(id);
  },
  async remove(id, person) {
    await core("group_remove", { id, member: accountId(person) });
    await refreshGroup(id);
  },
  async leave(id) {
    leaving.add(id);
    await core("group_leave", { id });
    demo.conversations = demo.conversations.filter((chat) => chat.id !== id);
  },
  async rename(id, name) {
    await core("group_rename", { id, name });
    await refreshGroup(id);
  },
  async setPhoto(id, photo) {
    const { args, bytes } = await photoArgs(photo);
    await core("group_photo_set", { id, ...args }, bytes);
    await refreshGroup(id);
    // The invite link's preview shows the new photo (a small copy; the core skips large ones).
    if (photo) {
      const small = await smallGroupPhoto(id);
      if (small) await core("group_link_preview", { id }, small).catch(() => {});
    }
  },
  async setAdmin(id, person, admin) {
    await core("group_role", { id, member: accountId(person), admin });
    await refreshGroup(id);
  },
  // Invite links (docs/specs/group-invite-links.md): the core keeps the token and secret in the
  // group's sealed record; the server gets the token's hash and a sealed preview only.
  async inviteLink(id) {
    const link = await core<CoreGroupLink | null>("group_link", { id });
    return link ? toInviteLink(link) : null;
  },
  async createInviteLink(id, options = {}) {
    const photo = await smallGroupPhoto(id);
    const link = await core<CoreGroupLink>("group_link_create", { id, reset: !!options.reset, expires_in_days: options.expiresInDays, max_joins: options.maxJoins, approval: options.approval }, photo);
    return toInviteLink(link);
  },
  async updateInviteLink(id, options) {
    return toInviteLink(await core<CoreGroupLink>("group_link_settings", { id, expires_in_days: options.expiresInDays, max_joins: options.maxJoins, approval: options.approval }));
  },
  async revokeInviteLink(id) {
    await core("group_link_revoke", { id });
  },
  async inspectInvite(link) {
    const r = await core<{ chat_id: string; name: string; photo?: string | null; members: number; member?: boolean; full?: boolean; approval?: boolean; capacity?: number }>("group_link_inspect", { token: link.token, key: link.key });
    return { chatId: r.chat_id, name: r.name, photo: r.photo ? `data:image/jpeg;base64,${r.photo}` : "", members: r.members, member: !!r.member, full: !!r.full, approval: r.approval !== false, capacity: r.capacity ?? GROUP_MEMBER_MAX };
  },
  async joinInvite(link, onWaiting) {
    // A guest's device registers now (after the name and terms in the join sheet).
    await connectDevice("chat");
    const asked = await core<{ id: string | null; state: string; chat_id: string }>("group_link_join", { token: link.token, key: link.key });
    const chatId = asked.chat_id;
    if (asked.state === "pending" && asked.id) {
      onWaiting?.("device");
      // An admin accepts (approval on), or a member's device adds this one when it is online.
      for (let state = asked.state; state !== "member";) {
        await new Promise((resolve) => setTimeout(resolve, JOIN_POLL_MS));
        const r = await core<{ state: string; waiting?: "approval" | "room" | null }>("group_link_request", { id: asked.id });
        state = r.state;
        if (state === "refused" || state === "declined" || state === "gone") throw new Error(`409: ${state}`);
        if (state === "pending") onWaiting?.(r.waiting ?? "device");
      }
    }
    await refreshChats();
    // The welcome is processed when the chat is read; then say "… joined via invite link" once.
    for (let tries = 0; tries < 40; tries++) {
      await readChat(chatId).catch(() => {});
      const info = await chatInfo(chatId);
      await applyChat(info);
      if (info.live_state === "ready") break;
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
    await core("group_link_announce", { id: chatId }).catch(() => {});
    await refreshGroup(chatId).catch(() => {});
    return chatId;
  },
  async approveJoin(id, request) {
    await core("group_link_approve", { id, request });
    await refreshJoinRequests(id);
    await refreshGroup(id);
  },
  async declineJoin(id, request) {
    await core("group_link_decline", { id, request });
    await refreshJoinRequests(id);
  },
};
/** Admins: the open join requests of each group (checked, names opened on this device). */
const joinRequests = new Map<string, GroupJoinRequest[]>();
async function refreshJoinRequests(id: string) {
  const list = await core<{ id: string; account_id: string; name: string; username?: string | null; guest: boolean; approved: boolean }[]>("group_link_requests", { id });
  setJoinRequests(id, list.map((r) => ({ id: r.id, personId: personId(r.account_id), name: r.name || r.username || "Someone", guest: r.guest, approved: r.approved })));
}
function setJoinRequests(id: string, list: GroupJoinRequest[]) {
  joinRequests.set(id, list);
  const chat = demo.conversations.find((entry) => entry.id === id);
  if (chat?.group) chat.group.joinRequests = list;
  changed();
}
const JOIN_POLL_MS = Number(import.meta.env.VITE_SOCIALHUB_JOIN_POLL_MS) || 1500;
type CoreGroupLink = { token: string; key: string; version: number; expires_at?: string | null; max_joins?: number | null; joins?: number; active?: boolean; approval?: boolean };
const toInviteLink = (link: CoreGroupLink) => ({
  token: link.token, key: link.key, version: link.version, expiresAt: link.expires_at ?? null,
  maxJoins: link.max_joins ?? null, joins: link.joins ?? 0, active: !!link.active, approval: link.approval !== false,
});
/** The group photo as a small JPEG for the link preview (at most 160 px, well under 48 KiB). */
async function smallGroupPhoto(id: string): Promise<ArrayBuffer | undefined> {
  const url = groupPhotos.get(id)?.url;
  if (!url) return undefined;
  try {
    const bitmap = await createImageBitmap(await (await fetch(url)).blob());
    const scale = Math.min(1, 160 / Math.max(bitmap.width, bitmap.height));
    const canvas = new OffscreenCanvas(Math.round(bitmap.width * scale), Math.round(bitmap.height * scale));
    canvas.getContext("2d")!.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    const blob = await canvas.convertToBlob({ type: "image/jpeg", quality: 0.8 });
    return blob.size <= 48 * 1024 ? await blob.arrayBuffer() : undefined;
  } catch {
    return undefined;
  }
}

/** The own public key draws the own generated avatar (what connections see without a photo). */
function rememberOwnKey(status: CoreStatus | null) {
  if (status?.account?.signing_public_key) rememberIdentityKey("me", status.account.signing_public_key);
  else forgetIdentityKey("me");
}

function signedIn(status: CoreStatus) {
  rememberOwnKey(status);
  session.status = status;
  session.phase = "signed_in";
  session.peopleSearchAllowed = false;
  // The list's cache key and the last-seen city, before the own profile arrives.
  setDirectoryAccount(status.account?.id ?? null);
  // First in the core's queue: the chat list (one request), before profile, people and feed.
  void refreshChats().catch(() => {});
  void core<{ plan: string; profile_status: string; account?: { interests?: CorePerson["interests"] } }>("me").then((account) => {
    void refreshOwnInterests(account.account ?? {});
    if (session.phase === "signed_in" && session.status?.account?.id === status.account?.id) {
      session.peopleSearchAllowed = account.plan !== "free" && account.profile_status === "validated";
    }
  }).catch(() => {});
  const name = status.account?.username ?? "You";
  demo.me.name = name;
  demo.me.handle = `@${name}`;
  // Never the fixture person's picture: the generated avatar until the own images are loaded.
  demo.me.avatar = ownPrivatePending ? LOADING_AVATAR : ownImages.private?.url ?? ownImages.public?.url ?? "";
  ownPhotoOpening = restoreOwnPhotos(status.account?.id).catch(() => {});
  demo.me.location = "";
  demo.me.currentCity = null;
  demo.me.homeCity = "";
  demo.me.country = "";
  demo.me.about = "";
  demo.me.tagline = "";
  demo.me.cover = "";
  // Never the fixture cover: no background until the own ones are loaded (accounts only).
  demo.me.background = null;
  demo.me.publicBackground = null;
  demo.me.interests = [];
  demo.me.privateInterests = [];
  delete demo.me.homeAddress;
  if (status.account?.username) setLocalUsername(status.account.username);
  void import("./language-sync").then(({ syncLanguage }) => syncLanguage(core)).catch(() => {});
  void Promise.all([refreshContacts(), refreshConnections()]).catch((e) => (session.error = String(e.message ?? e)));
  startSyncLoop();
  startSocial(socialSource);
  // Media sync (docs/specs/media-sync.md): register this browser (the core posts once a day) and
  // learn whether the account has a native app (the "Get the app to keep it" line).
  void import("../media-sync").then(({ registerMediaDevice }) => registerMediaDevice()).catch(() => {});
  // Calls (docs/specs/calls.md): ring while this page is open (a guest that is not online yet
  // has no calls; its polls fail quietly until it is).
  void import("../calls/real").then(({ startRealCalls }) =>
    startRealCalls({ core, self: () => session.status?.account?.id ?? null, refreshChat: readChat, preferences: realBackend.preferences }),
  );
  void refreshOwnImages().catch(() => {});
  void refreshOwnBackgrounds().catch(() => {});
  // The own private name (the profile shows it large, @username below; lib/display-name.ts).
  void core<{ shared?: SharedProfile }>("profile").then(({ shared }) => {
    if (session.phase !== "signed_in" || session.status?.account?.id !== status.account?.id) return;
    demo.me.privateName = shared?.name?.trim() || undefined;
    if (demo.me.privateName) setLocalName(demo.me.privateName);
  }).catch(() => {});
  // Private settings synced from the account's other devices (e.g. hiding posts with AI media).
  void import("../ai-filter").then(({ syncAiFilter }) => syncAiFilter()).catch(() => {});
  void import("../crosspost").then(({ syncBuffer }) => syncBuffer()).catch(() => {});
  void syncBlocks().catch(() => {});
  // The public name and city (People sorts by it; docs/specs/message-requests.md).
  void core<PublicProfileFields>("public_profile").then((fields) => {
    if (session.phase === "signed_in" && session.status?.account?.id === status.account?.id) applyPublicProfile(fields);
  }).catch(() => {});
}

/**
 * Without an account the own profile shows the private name (guests have no public username,
 * 30 Nov 2026) and no photo (the shared avatar helper draws the placeholder).
 */
export function applyGuestMe() {
  if (session.phase === "signed_in") return;
  const name = localProfile.name;
  demo.me.name = name || t("onboarding.guestProfileName");
  demo.me.privateName = name || undefined;
  demo.me.handle = "";
  demo.me.avatar = "";
  // No "connected" tick on your own guest portrait (that flag belongs to the fixture person).
  demo.me.connected = false;
  demo.me.location = "";
  demo.me.currentCity = null;
  demo.me.homeCity = "";
  demo.me.country = "";
  demo.me.about = "";
  demo.me.tagline = "";
  demo.me.cover = "";
  // Never the fixture cover: no background until the own ones are loaded (accounts only).
  demo.me.background = null;
  demo.me.publicBackground = null;
  demo.me.interests = [];
  demo.me.privateInterests = [];
  delete demo.me.homeAddress;
  // A guest's interests are private only (in the private profile on this device).
  if (session.status?.signed_in) void refreshOwnInterests();
}
/** Signup/login/passkey/pairing finished: the core returns the new status. */
export function adoptStatus(status: CoreStatus) {
  if (!status.signed_in) return;
  if (status.anonymous) {
    void clearOwnPhotos();
    rememberOwnKey(status);
    session.status = status;
    session.phase = "guest";
    applyGuestMe();
    if (status.guest_online) {
      void refreshChats().catch(() => {});
      // The public list is often here before the session is back, and it carries no answers.
      void showGuestJoins().catch(() => {});
      startSocial(socialSource);
    } else settleChatList();
  } else signedIn(status);
}

/**
 * The guest's device identity exists only after the name and consent sheet: create it now with
 * the name as its private name (end-to-end encrypted; no username), or give an identity from
 * before the sheet existed its name.
 */
export async function ensureGuestIdentity(reason: ProfileReason, detail?: ProfileDetail) {
  await claimDevice();
  if (session.phase === "signed_in") return;
  await requireLocalProfile(reason, detail);
  if (session.phase === "signed_out") adoptStatus(await core<CoreStatus>("guest_start", localProfile.name ? { name: localProfile.name } : undefined));
  else await syncProfileName();
  // The face picture goes into the end-to-end encrypted private profile, and from there sealed to
  // whoever they connect with; the server has no picture of someone without an account.
  const picture = localProfile.picture;
  if (picture) {
    const { shared } = await core<{ shared?: SharedProfile }>("profile");
    await core("profile_shared_set", { shared: { ...shared, photo: { mime: "image/jpeg", data: await base64(picture) } } });
    if (localProfile.picture === picture) localProfile.picture = null;
  }
  applyGuestMe();
}
/**
 * Keep the guest's private name (sent end-to-end to connections) and the local copy in step.
 * The core's private profile wins once it has a name. Migration (30 Nov 2026): a guest from
 * before private names has only a username (here or in the core); it becomes the private name
 * until they edit it.
 */
export async function syncProfileName() {
  if (session.phase !== "guest") return;
  const current = await core<{ username?: string | null; shared?: SharedProfile }>("profile").catch(() => null);
  if (!current) return;
  const saved = current.shared?.name?.trim() ?? "";
  if (saved) return setLocalName(saved);
  const name = localProfile.name || current.username || "";
  if (!name) return;
  setLocalName(name);
  await core("profile_private_name_set", { name });
}
/** While this tab holds the scanned code's ticket, a lost connection means waiting, not failing. */
async function patiently<T>(token: string, run: () => Promise<T>): Promise<T> {
  for (let tries = 0; ; tries++) {
    try { return await run(); }
    catch (error) {
      if (!/transport_failed|^50[234]\b/.test((error as Error).message) || !holdsClaim(token)) throw error;
      await new Promise((resolve) => setTimeout(resolve, Math.min(8_000, 500 * 2 ** Math.min(tries, 4))));
      if (!holdsClaim(token)) throw error;
    }
  }
}
export async function connectDevice(reason: ProfileReason = "connect") {
  await ensureGuestIdentity(reason);
  if (session.phase === "signed_in") return;
  if (session.phase !== "guest") throw new Error(t("errors.browserStorageUnavailable"));
  if (!session.status?.guest_online) {
    adoptStatus(await core<CoreStatus>("guest_connect"));
    // Told once, when the device identity is created on our server (data-inventory F7).
    notify(t(GUEST_EXPIRY_NOTICE));
  }
  await publishGuestPicture();
}
/**
 * The encrypted private profile was saved before this device was online; the core publishes it with the
 * next own code. Someone who only scans shows none, so whoever they connect with could not open their
 * picture: publish it before connecting. Still encrypted; only people with the profile key open it.
 */
async function publishGuestPicture() {
  const { shared, shared_published } = await core<{ shared?: SharedProfile; shared_published?: boolean }>("profile");
  if (shared?.photo && shared_published === false) await core("profile_shared_set", { shared });
}
/** Shown once when a guest's device first registers with the server. */
export const GUEST_EXPIRY_NOTICE: PlainMessageKey = "onboarding.guestExpiryNotice";

// ---- live connection state (requests, E2E usernames, chat activity) ----------------------

type CoreIntro = { name?: string | null; photo?: { mime: string; data: string } | null };
type CoreRequest = { id: string; sender?: CorePerson; peer?: CorePerson; name?: string | null; direction?: "incoming" | "outgoing"; intro?: CoreIntro | null; via?: string | null; created_at?: string };
/** A request row for People and Settings: the private name and photo they sealed to us, if any. */
function requestView(row: CoreRequest): PendingRequest {
  const person = row.sender ?? row.peer!;
  const name = row.intro?.name || row.name || peerName(person);
  const id = rememberPerson(person);
  const photo = row.intro?.photo ? `data:${row.intro.photo.mime};base64,${row.intro.photo.data}` : "";
  // Their private photo from the request, else one known already, else the generated avatar.
  const known = demo.people.find((entry) => entry.id === id);
  return { id: row.id, personId: id, name, avatar: photo || avatarSrc({ id, name, avatar: known?.avatar ?? "" }), photo: photo || undefined, via: row.via ?? undefined };
}
type CoreEmail = { connection_requests: boolean; message_requests?: boolean; native_app: boolean };
const emailView = (r: CoreEmail) => ({ connectionRequests: r.connection_requests, nativeApp: r.native_app });

/** A core `message_requests` row as presentation state (docs/specs/message-requests.md). */
interface CoreMessageRequest {
  id: string; state: "pending" | "accepted" | "declined"; chat_id: string | null; text: string | null;
  picture_reply?: { owner: string; picture: string } | null;
  person: { id: string; username: string; name: string; city: string | null; photo_version: number | null };
}
function messageRequestView(row: CoreMessageRequest): MessageRequest {
  const id = personId(row.person.id);
  const avatar = publicPhotoUrl(row.person.id, row.person.photo_version);
  if (row.person.name) requestNames.set(id, row.person.name);
  return {
    id: row.id, personId: id, name: row.person.name || row.person.username, username: row.person.username,
    city: row.person.city, avatar: avatar || avatarSrc({ id, name: row.person.name, avatar: "" }),
    text: row.text, state: row.state, chatId: row.chat_id,
    ...(row.picture_reply ? { pictureReply: { owner: personId(row.picture_reply.owner), picture: row.picture_reply.picture } } : {}),
  };
}
async function messageRequestList(declined = false) {
  const r = await core<{ incoming: CoreMessageRequest[]; outgoing: CoreMessageRequest[] }>("message_requests", { declined });
  return { incoming: r.incoming.map(messageRequestView), outgoing: r.outgoing.map(messageRequestView) };
}

let displayedConnectionRevision: number | undefined;
/** Connections that still get the place chosen on the code screen; kept until it went through. */
const placesDue = new Map<string, { peer: string; at: string }>();
const placesDone = new Set<string>();
let agreedPlaces: Record<string, unknown> = {};
/**
 * Someone scanned the code while a chosen place counted ("You're meeting here"): it goes to them in
 * the sealed peer card, like a later edit of "where we met". A place they already chose stays.
 */
async function sharePickedPlaces(rows: CoreRequest[]) {
  for (const row of rows) {
    if (row.direction !== "incoming" || row.via !== "qr" || !row.created_at || placesDone.has(row.id) || placesDue.has(row.id)) continue;
    const peer = (row.sender ?? row.peer)?.id;
    if (peer && pickedMeetingFor(Date.parse(row.created_at))) placesDue.set(row.id, { peer, at: row.created_at });
    else placesDone.add(row.id);
  }
  if (!placesDue.size) return;
  // What they may have sent since the last look.
  await socialSource.names();
  for (const [id, { peer, at }] of [...placesDue]) {
    const place = pickedMeetingFor(Date.parse(at));
    if (place && !agreedPlaces[peer]) await core("meeting_place_share", { peer_id: peer, place: toCorePlace({ ...place, date: new Date(at).toISOString() }) });
    placesDue.delete(id);
    placesDone.add(id);
  }
}

const socialSource = {
  async messageRequests() {
    if (session.phase !== "signed_in") return { incoming: [], outgoing: [] };
    return messageRequestList();
  },
  claimAcceptanceNotice(id: string) {
    return core<boolean>("connection_acceptance_notice_claim", { id });
  },
  async acceptanceNotices() {
    const rows = await core<CoreRequest[]>("connection_acceptance_notices");
    if (rows.length) await refreshConnections().catch(() => {});
    if (rows.length || placesDue.size) await sharePickedPlaces(rows).catch(() => {});
    return rows.map((row) => ({ ...requestView(row), automatic: row.direction === "incoming" }));
  },
  async requests() {
    const rows = await core<CoreRequest[]>("connection_requests");
    const map = requestView;
    return {
      incoming: rows.filter((row) => (row.direction ?? "incoming") === "incoming").map(map),
      outgoing: rows.filter((row) => row.direction === "outgoing").map(map),
    };
  },
  async names() {
    const synced = await core<{ names: Record<string, string>; private_names?: Record<string, string>; mutuals?: Record<string, string[]>; meeting_places?: Record<string, import("../types").MeetingPlace>; home_addresses?: Record<string, CorePlace>; private_image_versions?: Record<string, string>; contacts_changed?: boolean; connection_revision?: number }>("peer_cards_sync");
    // A contact entry linked to a connection took the newer "where we met" from them.
    if (synced.contacts_changed) await refreshContacts();
    if (session.phase === "signed_in" && await core<boolean>("contact_invites_sync").catch(() => false)) {
      await refreshContacts();
      void syncNow();
    }
    const versions = synced.private_image_versions;
    if (versions && (
      Object.keys(privateImageVersions).length !== Object.keys(versions).length ||
      Object.entries(versions).some(([peer, version]) => privateImageVersions[peer] !== version)
    )) {
      privateImageVersions = versions;
      lastPeerImagePoll = Date.now();
      void refreshPeerImages();
    } else if (Date.now() - lastPeerImagePoll >= PEER_IMAGE_MS) {
      lastPeerImagePoll = Date.now();
      void refreshPeerImages();
    }
    // Another own device may have replaced the own private picture or background.
    refreshOwnMediaIfDue();
    applyMutuals(synced.mutuals);
    agreedPlaces = synced.meeting_places ?? {};
    for (const [peer, place] of Object.entries(agreedPlaces as Record<string, import("../types").MeetingPlace>)) {
      const connected = demo.people.find(({ id }) => id === personId(peer));
      if (connected && JSON.stringify(connected.meetingPlace) !== JSON.stringify(place)) connected.meetingPlace = place;
    }
    applyPeerHomes(synced.home_addresses ?? {});
    applyPeerEventMarks((synced as { event_marks?: Record<string, { i: string; s: "g" | "i" }[]> }).event_marks ?? {});
    applyPeerSpaceCheckins((synced as { space_checkins?: Record<string, PeerSpaceCheckin> }).space_checkins ?? {});
    // Connections are shown by their private name; everyone else by their username.
    cardNames = { names: synced.names, private_names: synced.private_names };
    for (const [id, name] of Object.entries(synced.private_names ?? {})) knownNames.set(id, name);
    const names = shownNames();
    const namesChanged = JSON.stringify(names) !== JSON.stringify(social.names);
    if (namesChanged || synced.connection_revision !== displayedConnectionRevision) {
      if (namesChanged) {
        social.names = names;
        // A direct chat's title is known now; the list's own refresh below waits for the network.
        for (const chat of demo.conversations) {
          const id = chat.personIds[0]?.slice(AUTHOR_PREFIX.length);
          if (chat.group || chat.request || chat.personIds.length !== 1 || !names[id]) continue;
          const title = displayName(id, names[id]);
          if (chat.title !== title) chat.title = title;
        }
      }
      await refreshConnections();
      displayedConnectionRevision = synced.connection_revision;
      // Chat titles use the card names too (profile link chats).
      if (namesChanged) void refreshChats().catch(() => {});
    } else if (connectedIds) dropFormerConnections();
    return shownNames();
  },
  async chats() {
    // The list and every chat's details in one request (also what the Chats tab shows).
    const chats = await refreshChats();
    // People asking to join through a group's invite link: this device checks and adds them.
    for (const { id, join_requests } of chats) {
      const chat = demo.conversations.find((entry) => entry.id === id);
      if (join_requests && Date.now() - (lastJoinPass.get(id) ?? 0) >= 4000) {
        lastJoinPass.set(id, Date.now());
        void core("group_maintain", { id, limit: 40 }).then(() => refreshGroup(id)).catch(() => {});
        // Admins see who asks (Accept / Decline in the chat).
        if (chat?.group?.admins.includes("me")) void refreshJoinRequests(id).catch(() => {});
      } else if (!join_requests && joinRequests.get(id)?.length) {
        setJoinRequests(id, []);
      }
    }
    return chats.map(({ id, sequence }) => ({ id, sequence: sequence ?? 0 }));
  },
  async latest(chatId: string) {
    await readChat(chatId);
    const chat = demo.conversations.find((entry) => entry.id === chatId);
    const message = chat?.messages.at(-1);
    if (!chat || !message) return null;
    const sender = demo.people.find((person) => person.id === message.authorId);
    // Groups: "Lena in Supper club", with the group's picture. Muted chats show no banner.
    if (isMuted(chat, new Date())) return null;
    const name = sender?.name ?? chat.title;
    return {
      sender: chat.group ? `${name} in ${chat.title}` : name, text: messagePreview(message), own: message.authorId === "me", sequence: message.sequence,
      avatar: chat.group ? groupAvatar(chat) : sender ? avatarSrc(sender) : undefined,
    };
  },
};

/** Sign out and clear this browser completely: the device key, the journal, the local username,
 * consent record, preferences and every other SocialHub storage (owner decision 28 Nov 2026). */
export async function signOut() {
  closePageReader();
  // This browser stops getting the account's reminders.
  await dropPush(reminders).catch(() => {});
  reminderWakes = {};
  // An unfinished post belongs to this account: drop its uploads and the stored draft.
  uploads.discardAll();
  await discardPostDraft().catch(() => {});
  await discardVoiceDrafts().catch(() => {});
  stopSyncLoop();
  stopSocial();
  saverStop?.();
  await clearFeed().catch(() => {});
  await forgetDiscovery();
  forgetDirectory();
  setDirectoryAccount(null);
  void import("../crosspost").then(({ bufferState }) => { bufferState.view = null; }).catch(() => {});
  Object.assign(ownPublic, { name: null, city: null, point: null, loaded: false });
  ++feedRevision;
  await core("sign_out").catch(() => undefined);
  stopCore();
  const { wipeDevice } = await import("../privacy/device-data");
  await wipeDevice();
  location.assign("/");
}

// ---- background sync --------------------------------------------------------------------

let timer: ReturnType<typeof setInterval> | undefined;
let syncing = false;
/** Pull/merge/push contacts; refresh the list only when something changed. */
export async function syncNow() {
  if (syncing || session.phase !== "signed_in" || devicePause.on) return;
  syncing = true;
  try {
    // Reminders set, moved or done on your other devices, and which chats wait for a reply.
    if (Date.now() - lastReminderPull >= REMINDER_PULL_MS) {
      lastReminderPull = Date.now();
      void refreshReminders().catch(() => {});
      void refreshScheduledMessages().catch(() => {});
      void refreshChats().catch(() => {});
    }
    void lastSeenActivity().catch(() => {});
    const r = await core<CoreSyncResult>("contacts_sync");
    session.lastSync = new Date().toISOString();
    if (r.pulled || r.pushed || r.pending !== session.pending) await refreshContacts();
  } catch (error) {
    session.error = String((error as Error).message ?? error);
  } finally {
    syncing = false;
  }
}
let lastReminderPull = 0;
const REMINDER_PULL_MS = Number(import.meta.env.VITE_SOCIALHUB_REMINDER_PULL_MS) || 20_000;
const SYNC_MS = Number(import.meta.env.VITE_SOCIALHUB_SYNC_MS) || 4000;
function startSyncLoop() {
  stopSyncLoop();
  timer = setInterval(() => {
    if (document.visibilityState === "visible") void syncNow();
  }, SYNC_MS);
  window.addEventListener("focus", onFocus);
}
function stopSyncLoop() {
  if (timer) clearInterval(timer);
  timer = undefined;
  window.removeEventListener("focus", onFocus);
}
const onFocus = () => {
  void syncNow();
  refreshOwnMediaIfDue(OWN_FOCUS_MS);
};

// ---- passkeys (WebAuthn runs here; the core does every key operation) ----------------------

const toB64 = (buffer: ArrayBuffer) => {
  let s = "";
  for (const b of new Uint8Array(buffer)) s += String.fromCharCode(b);
  return btoa(s);
};
/**
 * The credential as the server reads it. `clientExtensionResults` is left out on purpose:
 * with PRF it can contain the PRF output, which must never leave this device.
 */
function credentialJson(credential: PublicKeyCredential) {
  const { id, rawId, type, response, authenticatorAttachment } = credential.toJSON();
  return { id, rawId, type, response, authenticatorAttachment };
}
function prfOf(credential: PublicKeyCredential) {
  const first = credential.getClientExtensionResults().prf?.results?.first;
  if (!first) throw new Error("passkey_prf_unavailable");
  return toB64(first instanceof ArrayBuffer ? first : (first as ArrayBufferView).buffer as ArrayBuffer);
}
type Options = { challenge_id: string; options: PublicKeyCredentialRequestOptionsJSON };
/**
 * Discoverable passkey login (docs/specs/login.md): no email, so nothing says whether an address
 * has an account. The first assertion finds the account, the second gets the PRF output that
 * unlocks it.
 */
export async function passkeyLogin() {
  const start = await core<Options>("passkey_login_options", {});
  const found = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(start.options) })) as PublicKeyCredential | null;
  if (!found) throw new Error("passkey_cancelled");
  const next = await core<Options>("passkey_login_discover", { challenge_id: start.challenge_id, credential: credentialJson(found) });
  const credential = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(next.options) })) as PublicKeyCredential | null;
  if (!credential) throw new Error("passkey_cancelled");
  adoptStatus(await core<CoreStatus>("passkey_login_finish", { challenge_id: next.challenge_id, credential: credentialJson(credential), prf: prfOf(credential) }));
}
export async function recoverUsingPasskey(email: string, verificationId: string, code: string, password: string) {
  const started = await core<Options>("recover_passkey_options", { email, verification_id: verificationId, code });
  const credential = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(started.options) })) as PublicKeyCredential | null;
  if (!credential) throw new Error("passkey_cancelled");
  adoptStatus(await core<CoreStatus>("recover_passkey_finish", {
    email, password, challenge_id: started.challenge_id, credential: credentialJson(credential), prf: prfOf(credential),
  }));
}

export async function enrollPasskey() {
  const start = await core<{ challenge_id: string; options: PublicKeyCredentialCreationOptionsJSON }>("passkey_register_options");
  const created = (await navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(start.options) })) as PublicKeyCredential | null;
  if (!created) throw new Error("passkey_cancelled");
  const registered = await core<{ credential_id: string; next: Options }>("passkey_register_finish", { challenge_id: start.challenge_id, credential: credentialJson(created) });
  const assertion = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(registered.next.options) })) as PublicKeyCredential | null;
  if (!assertion) throw new Error("passkey_cancelled");
  await core("passkey_enroll", { challenge_id: registered.next.challenge_id, credential_id: registered.credential_id, credential: credentialJson(assertion), prf: prfOf(assertion) });
}

// ---- pairing links ----------------------------------------------------------------------

/** A `#purpose=device-pair&pair_id=…&receiving_public_key=…` link (QR or pasted), or null. */
export function parsePairLink(text: string): { pair_id: string; receiving_public_key: string } | null {
  const hash = text.includes("#") ? text.slice(text.indexOf("#") + 1) : text;
  const p = new URLSearchParams(hash);
  const pair_id = p.get("pair_id"), receiving_public_key = p.get("receiving_public_key");
  return p.get("purpose") === "device-pair" && pair_id && receiving_public_key ? { pair_id, receiving_public_key } : null;
}

// ---- the Backend the UI calls -------------------------------------------------------------

// ---- chat reminders (docs/specs/chat-reminders.md) -----------------------------------------

/** Manual reminder id → chat id (from the encrypted record; for the service worker). */
let reminderWakes: Record<string, string> = {};
type ReminderRecord = Record<string, { at: string; wake: string }>;
function applyReminders(record: ReminderRecord) {
  reminderWakes = Object.fromEntries(Object.entries(record).map(([chat, { wake }]) => [wake, chat]));
  for (const chat of demo.conversations) {
    const at = record[chat.id]?.at ?? null;
    if ((chat.reminder ?? null) !== at) chat.reminder = at;
  }
}
let reminderRefresh: Promise<void> | undefined;
function refreshReminders() {
  if (session.phase !== "signed_in") return Promise.resolve();
  reminderRefresh ??= core<ReminderRecord>("chat_reminders")
    .then(applyReminders)
    .finally(() => {
      reminderRefresh = undefined;
    });
  return reminderRefresh;
}

const reminders: RemindersBackend = {
  available: () => session.phase === "signed_in",
  refresh: refreshReminders,
  async set(chatId, at, done) {
    applyReminders(await core<ReminderRecord>("chat_reminder_set", { id: chatId, at, done: !!done }));
  },
  async delay() {
    return (await core<{ delay_minutes: number | null }>("reply_reminders")).delay_minutes;
  },
  async setDelay(minutes) {
    await core("reply_reminders_set", { delay_minutes: minutes });
  },
  wakes: () => reminderWakes,
  async pushKey() {
    return (await core<{ public_key: string }>("push_key")).public_key;
  },
  async subscribe(id, subscription) {
    await core("push_subscribe", { id, ...subscription });
  },
  async unsubscribe(id) {
    await core("push_unsubscribe", { id });
  },
  async pushTest(endpoint) {
    return core<PushTestWire>("push_test", endpoint ? { endpoint } : {});
  },
  // Content notifications (docs/specs/push-notifications.md "Content notifications").
  async notificationKey(publicKey) {
    await core("notification_key_register", { public_key: publicKey });
  },
  notificationSettings: () => core<NotificationSwitches>("notification_settings"),
  setNotificationSettings: (settings) => core<NotificationSwitches>("notification_settings_set", settings),
};

let scheduledMessages: import("../scheduled-messages").ScheduledMessage[] = [];
let scheduleRefresh: Promise<void> | undefined;

function refreshScheduledMessages(): Promise<void> {
  const load = () => core<{ items: typeof scheduledMessages }>("scheduled_messages");
  scheduleRefresh ??= (async () => {
    const listing = await load();
    for (const item of listing.items) {
      if (item.status !== "waiting_for_sender" || !item.body) continue;
      await core("message_schedule_prepare", { id: item.id, chat_id: item.chat_id, revision: item.revision })
        .catch(() => undefined);
    }
    const items = listing.items.some((item) => item.status === "waiting_for_sender") ? (await load()).items : listing.items;
    if (JSON.stringify(items) !== JSON.stringify(scheduledMessages)) {
      scheduledMessages = items;
      changed();
    }
  })().finally(() => { scheduleRefresh = undefined; });
  return scheduleRefresh;
}

const realBackend: Backend = {
  communities: realCommunities,
  messageSchedules: (chat) => ({
    items: scheduledMessages.filter((item) => item.chat_id === chat),
    async save(args) {
      await core("message_schedule_prepare", { ...args, chat_id: chat });
      await scheduleRefresh?.catch(() => {});
      await refreshScheduledMessages();
    },
    async cancel(id) {
      await core("message_schedule_cancel", { id });
      await scheduleRefresh?.catch(() => {});
      await refreshScheduledMessages();
    },
  }),
  mode: "real",
  reminders,
  // Paid plans for email accounts (guests have no plan to buy).
  get billing() {
    if (session.phase !== "signed_in" || session.status?.anonymous) return undefined;
    return {
      status: () => core<BillingStatus>("billing_status"),
      checkout: (plan: PaidPlan, interval: BillingInterval) => core<{ url: string; kind: "checkout" | "change" }>("billing_checkout", { plan, interval }),
      portal: () => core<{ url: string }>("billing_portal"),
      finish: (session: string) => core<BillingStatus>("billing_return", { session }),
      welcomeSeen: async () => { await core("billing_welcome_seen"); },
    };
  },
  get savedWhere() { return session.phase === "signed_in" ? "to your account" : "in this browser"; },
  get deletedWhere() { return session.phase === "signed_in" ? "from your account" : "from this browser"; },
  get privacy() { return privacy; },
  get security() { return security; },
  get account() { return ownAccount; },
  get history() { return session.phase === "signed_in" && !session.status?.anonymous ? history : undefined; },
  get appLockPin() { return appLockPin; },
  contacts: {
    async setBackground(id, file) {
      await core("contact_background_set", { id }, await file?.arrayBuffer());
      await refreshContacts();
      void syncNow();
    },
    async save(draft: ContactDraft, id?: string): Promise<SavedContact> {
      await ensureGuestIdentity("contact");
      const existing = id ? demo.contacts.find((c) => c.id === id) : undefined;
      const bytes = draft.photo ? await draft.photo.arrayBuffer() : undefined;
      const removePhoto = !!existing?.photoId && !draft.photoId && !draft.photo;
      const saved = await core<CoreContact>("contact_save", { id, form: toCoreForm(draft, existing), remove_photo: removePhoto }, bytes);
      await refreshContacts();
      void syncNow();
      return demo.contacts.find((c) => c.id === saved.id) ?? toSavedContact(saved);
    },
    async importLocal(draft, id) {
      if (session.phase === "signed_out") await ensureGuestIdentity("contact");
      const existing = id ? demo.contacts.find((contact) => contact.id === id) : undefined;
      const saved = await core<CoreContact>("contact_import", { id, form: toCoreForm(draft, existing) }, await draft.photo?.arrayBuffer());
      await refreshContacts();
      return demo.contacts.find((contact) => contact.id === saved.id) ?? toSavedContact(saved);
    },
    async remove(id: string) {
      await core("contact_delete", { id });
      demo.contacts = demo.contacts.filter((c) => c.id !== id);
      void syncNow();
    },
  },
  crosspost: {
    async get() {
      if (session.phase !== "signed_in") return { connected: false };
      return core<BufferView>("buffer");
    },
    connect: (key, provider, target) => core<BufferView>("buffer_connect", { key, provider, target }),
    refresh: (id) => core<BufferView>("buffer_refresh", { id }),
    choose: (choice) => core<BufferView>("buffer_choose", choice),
    disconnect: (id) => core<BufferView>("buffer_disconnect", { id }),
    check: (channels, text, media) => core<Record<string, CrosspostProblem[]>>("crosspost_check", { channels, text, media }),
    send: (post_id, channels, mode) => core<CrosspostResult>("crosspost", { post_id, channels, mode }),
    retry: (post_id, channels) => core<CrosspostResult>("crosspost_retry", { post_id, channels }),
    resume: () => core<{ sent: string[] }>("crosspost_resume"),
  },
  birthdays: {
    get: () => core<import("../birthdays").OwnBirthday>("birthday"),
    set: (change) => core<import("../birthdays").OwnBirthday>("birthday_set", { change }),
  },
  preferences: {
    async get() {
      if (session.phase !== "signed_in") return null;
      return core<Record<string, unknown>>("preferences");
    },
    async set(key, value) {
      if (session.phase !== "signed_in") return;
      await core("preference_set", { key, value });
    },
  },
  posts: {
    async get(id) {
      const result = await core<{ posts: CorePost[] }>("post_get", { id });
      return result.posts[0] ? toPost(result.posts[0]) : null;
    },
    async sharedPost(id) {
      const result = await core<{ state: "available" | "deleted" | "unavailable"; post?: CorePost }>("shared_post", { id });
      if (result.state !== "available" || !result.post) return { state: result.state === "deleted" ? "deleted" : "unavailable" };
      const post = toPost(result.post);
      if (!post) return { state: "unavailable" };
      return { state: "available", post, author: personById(post.authorId) ?? demo.me };
    },
    async refresh() { await refreshConnections(); await refreshFeed(); },
    hasOlder: () => session.feedCursor !== null,
    async loadOlder() {
      const before = session.feedCursor;
      if (before === null) return;
      const revision = feedRevision;
      const page = await core<FeedPage>("feed_page", { before, limit: 30 });
      if (revision !== feedRevision || before !== session.feedCursor) return;
      const existing = new Set(demo.posts.map((post) => post.id));
      demo.posts.push(...page.posts.map(toPost).filter((post): post is Post => !!post && !existing.has(post.id)));
      session.feedCursor = page.next_cursor;
    },
    async like(post) {
      const like = !post.liked;
      await core("post_like", { id: post.id, like });
      post.likes += like ? 1 : -1;
      post.liked = like;
    },
    async replies(post) {
      const page = await core<FeedPage>("post_replies", { id: post.id });
      // The picture beside a comment is the author's own, also for people you haven't met.
      for (const { author_id, author_key } of page.posts) if (personId(author_id) !== "me") rememberIdentityKey(personId(author_id), author_key);
      return page.posts.filter((entry) => entry.body_access === "available" && typeof entry.text === "string")
        .filter((entry) => !isBlocked(personId(entry.author_id)))
        .reverse().map(({ id, author, author_id, text, met_author, edited_at, created_at }) => ({
          id, author, authorId: personId(author_id), text: text!, createdAt: created_at,
          // The core says whether the commenter has met the post's author; links from others stay plain text.
          metAuthor: met_author === true,
          ...(edited_at ? { editedAt: edited_at } : {}),
        }));
    },
    async reply(post, text) {
      // A comment inherits the post's audience (the core seals it for the post's own audience).
      const result = await core<{ id: string; status?: string; moderation?: PostModeration }>("post", { text, audience: post.audience, parent: post.id });
      return { id: result.id, status: result.status ?? "published", statement: result.moderation?.statement, moderation: result.moderation };
    },
    async deleteComment(post, comment) {
      if (comment.authorId === "me" || comment.authorId === session.status?.account?.id) await core("post_delete", { id: comment.id });
      else await core("comment_delete", { post: post.id, id: comment.id });
    },
    postReportReceipt({ id }) {
      return core<CoreReportAnswer | null>("post_report_receipt", { id });
    },
    async reportPost(target, category, hide = false) {
      const answer = await core<CoreReportAnswer>("report", { kind: "post", id: target.id, category, hide });
      if (hide) dropReported(target.id, target.parent);
      if (!target.parent && (hide || answer.result === "removed")) forgetSavedPost(target.id);
      return answer;
    },
    async requestHumanReview(reportId, note) {
      await core("report_human_review", { id: reportId, note: note ?? "" });
    },
    async hide({ id }) {
      await core("post_hide", { id });
      forgetSavedPost(id);
    },
    async editHistory(post) {
      const { versions } = await core<{ versions: { revision: number; created_at: string; text: string; place: string | null }[] }>(
        "post_edit_history", { id: post.id },
      );
      return versions.map(({ revision, created_at, text, place }) => ({ revision, createdAt: created_at, text, place: place ?? undefined }));
    },
    async edit(post, changes) {
      const args: Record<string, unknown> = { id: post.id };
      if (changes.text !== undefined) args.text = changes.text;
      if (changes.location !== undefined) {
        const l = changes.location;
        args.location = l ? { precision: l.precision, label: l.label, lat_e6: Math.round(l.latitude * 1e6), lon_e6: Math.round(l.longitude * 1e6) } : null;
      }
      const result = await core<{ id: string; status: string; applied: boolean; revision?: number; moderation?: PostModeration }>("post_edit", args);
      forgetRemoteMedia(post.id);
      if (result.applied) await refreshFeed();
      return { status: result.status, applied: result.applied, revision: result.revision, statement: result.moderation?.statement, moderation: result.moderation };
    },
    async appeal(postId, note) {
      const result = await core<{ status: string }>("post_appeal", { id: postId, note: note ?? "" });
      const own = demo.posts.find((entry) => entry.id === postId);
      if (own) own.appeal = { status: result.status ?? "pending" };
      return { status: result.status ?? "pending" };
    },
    async setPaidPartnership(postId, paid) {
      const result = await core<{ status?: string; paid_partnership?: boolean }>("post_paid_partnership", { id: postId, paid_partnership: paid });
      const own = demo.posts.find((entry) => entry.id === postId);
      if (own) own.paidPartnership = paid;
      // A post that waited for this answer is published (or held) now.
      await refreshFeed();
      return { status: result.status };
    },
    uploads,
    async moderation() {
      if (session.phase !== "signed_in") return null;
      return core<ModerationStanding>("moderation_status");
    },
    async freezeReview(note) {
      await core("moderation_freeze_review", { note });
    },
    async noticesSeen(ids) {
      if (session.phase !== "signed_in" || !ids.length) return;
      await core("moderation_notices_seen", { ids });
    },
    async quota() {
      if (session.phase !== "signed_in") return null;
      return core<PostQuota>("post_quota");
    },
    async schedules() {
      const result = await core<{ items: { id: string; scheduled_at: string; status: string; text?: string; revision?: number }[] }>("scheduled_posts");
      return {
        items: result.items.map((row) => ({
          id: row.id, chat_id: "", due_at: row.scheduled_at, revision: row.revision ?? 0,
          status: row.status === "scheduled" ? "scheduled" : "failed",
          body: row.text == null ? undefined : { text: row.text },
        })),
        async save({ id, text, due_at }) {
          const original = result.items.find((row) => row.id === id);
          if (!id || !original) throw new Error("scheduled_post_changed");
          await core("post_reschedule", { id, scheduled_at: due_at, ...(text !== original.text ? { text } : {}) });
        },
        async cancel(id) { await core("post_schedule_cancel", { id }); },
      };
    },
    async scheduleBuffer(id, channels) {
      const result = await core<CrosspostResult>("crosspost", { post_id: id, channels, mode: "schedule" });
      return channels.every((channel) => result.crossposts?.some((job) => job.channel_id === channel && job.status === "queued"));
    },
    poll: (id) => core("post_poll", { id }),
    voteInPoll: (id, answers) => core("post_poll_vote", { id, answers }),
    drafts: syncedDrafts,
    async publish({ text, audience, location, media, audio, paidPartnership, scheduleAt, poll, draftId }, progress) {
      const place = location ? { precision: location.precision, label: location.label, lat_e6: Math.round(location.latitude * 1e6), lon_e6: Math.round(location.longitude * 1e6) } : null;
      const visuals = media ?? [];
      const items = audio ? [...visuals, audio] : visuals;
      // Usually uploaded already while the post was written; otherwise this starts or resumes them.
      // On an error the uploads stay, so trying again doesn't send them again.
      const handles = await uploads.ready(items, progress, audience === "public");
      progress?.(audience === "public" ? { stage: "checking" } : { stage: "sending" });
      const result = await core<{ id: string; status?: string; moderation?: PostModeration }>("post", { text, audience, location: place, media: handles, drawings: visuals.map((item) => item.drawing && JSON.stringify(item.drawing)), audio_transcript: audio?.transcript, ...(poll ? { poll } : {}), ...(draftId ? { draft: draftId } : {}), video_minutes: videoMinutes(visuals), schedule_at: scheduleAt, ...(paidPartnership !== undefined ? { paid_partnership: paidPartnership } : {}) });
      // `post` used the handles, whatever the outcome.
      uploads.consumed(items.map(({ id }) => id));
      const status = (result.status as PublishResult["status"]) ?? "published";
      if (status === "blocked") {
        // Not stored as a post: the draft stays in the composer, so upload its media again.
        for (const item of visuals) uploads.add(item);
      } else if (result.status !== "needs_paid_promotion_answer") await refreshFeed();
      return { id: result.id, status, reason: result.moderation?.reason, moderation: result.moderation };
    },
    async remove(post) {
      await core("post_delete", { id: post.id });
      forgetRemoteMedia(post.id);
      demo.posts = demo.posts.filter((entry) => entry.id !== post.id);
    },
    async report({ kind, id, reason, note, text, chatId, images }) {
      const target = kind === "profile" && id.startsWith(AUTHOR_PREFIX) ? id.slice(AUTHOR_PREFIX.length) : id;
      const result = await core<{ restricted?: boolean }>("report", { kind, id: target, reason, note: note ?? "", text, chat_id: chatId, images: images ?? [] });
      if (kind === "post") demo.posts = demo.posts.filter((entry) => entry.id !== id);
      return { restricted: !!result.restricted };
    },
    async changeAudience(post, audience) {
      const result = await core<{ id: string; status?: string; visibility?: string; moderation?: PostModeration }>("post_audience", { id: post.id, audience });
      forgetRemoteMedia(post.id);
      const status = (result.status as PostStatus | undefined) ?? "published";
      await refreshFeed();
      return { id: result.id, status, reason: result.moderation?.reason, moderation: result.moderation };
    },
    async shareLink(post) {
      const link = await core<{ url_path: string; key?: string }>("post_share_link", { id: post.id });
      if (link.key) {
        post.sharedByLink = true;
        const own = demo.posts.find((entry) => entry.id === post.id);
        if (own) own.sharedByLink = true;
      }
      return shareUrl(link.url_path, link.key);
    },
    async stopSharing(post) {
      await core("post_stop_sharing", { id: post.id });
      forgetRemoteMedia(post.id);
      post.sharedByLink = false;
      await refreshFeed();
    },
    async openShared(token, key) {
      let view: CorePost & { previous_versions?: { revision: number; created_at: string; text: string; place: string | null }[] };
      try {
        view = await core<typeof view>("shared_post_open", { token, key });
      } catch {
        // Stopped, expired or a cut-off link: the same plain answer for all of them.
        return null;
      }
      const id = `shared-${view.id}`;
      if (view.media?.length) registerRemoteMedia(id, view.media, (index, part) => core<ArrayBuffer>("post_media", { post: view.id, index, part }));
      const location: PostLocation | undefined = view.location
        ? { precision: view.location.precision, label: view.location.label, latitude: view.location.lat_e6 / 1e6, longitude: view.location.lon_e6 / 1e6 }
        : undefined;
      const post: Post = {
        id, authorId: "shared", text: view.text ?? "", createdAt: view.created_at,
        time: new Date(view.created_at).toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }),
        // Shown without any audience label (PostCard `sharedLink`).
        audience: "public", liked: false, likes: 0, comments: [],
        editedAt: view.edited_at ?? undefined,
        previousVersions: view.previous_versions?.map(({ revision, created_at, text, place }) => ({
          revision, createdAt: created_at, text, place: place ?? undefined,
        })),
        ...(location ? { location } : {}),
      };
      const authorId = view.author_id ? personId(view.author_id) : undefined;
      if (authorId && authorId !== "me") rememberIdentityKey(authorId, view.author_key);
      return { post, author: sharedAuthor(view.author, authorId), authorId, sourceId: view.id };
    },
    async setProfilePin(id, pinned) {
      const result = await core<{ profile_pinned_at: string | null }>("post_profile_pin", { id, pinned });
      for (const post of demo.posts) {
        if (post.id === id) post.profilePinnedAt = result.profile_pinned_at ?? undefined;
      }
      return result.profile_pinned_at;
    },
    async authorPosts(personId) {
      const author = personId === "me" ? session.status?.account?.id : personId.startsWith(AUTHOR_PREFIX) ? personId.slice(AUTHOR_PREFIX.length) : undefined;
      if (!author) return [];
      // A guest who met them by QR reads their met posts too (Marco, 6 Dec 2026); the server
      // checks the connection and the audience grant per post.
      const guestOnline = session.phase === "guest" && !!session.status?.guest_online;
      if (session.phase !== "signed_in" && !guestOnline) {
        // Without an account (a post opened by share link): the author's public posts only.
        const response = await fetch(`${API_URL}/public/authors/${encodeURIComponent(author)}/posts`);
        if (!response.ok) throw new Error(t("errors.publicPostsUnavailable"));
        const { posts } = await response.json() as { posts: PublicPost[] };
        return posts.map((post) => {
          registerPublicPostMedia(post);
          return publicPostView(post, personId);
        });
      }
      const page = await core<FeedPage>("author_page", { id: author, limit: 50 });
      const posts = new Map([...page.posts, ...(page.pinned_posts ?? [])].map((post) => [post.id, post]));
      return [...posts.values()].map(toPost).filter((post): post is Post => !!post);
    },
  },
  events: {
    async refresh(interests) {
      const tags = interests?.length ? interests.join(",") : undefined;
      let items: CoreItemView[];
      if (session.phase === "signed_in") {
        ({ items } = await core<{ items: CoreItemView[] }>("events", tags ? { interests: tags } : {}));
      } else {
        const catalog = await publicCatalog<{ events: CoreItemView[]; community_events?: CoreItemView[] }>(`events${tags ? `?interests=${encodeURIComponent(tags)}` : ""}`);
        items = [...catalog.events, ...(catalog.community_events ?? [])];
      }
      demo.events = items.map(toEvent).filter((e): e is EventItem => !!e);
      // The built-in conference schedule isn't in the server's list: mark it from the same list.
      if (session.phase === "signed_in") {
        const settings = await core<MarkedPreferences>("preferences").catch(() => null);
        if (settings) applyMarked(settings);
        await keepGuestJoins().catch(() => {});
      } else {
        applyJoined(guestJoins().listings, []);
        await showGuestJoins();
      }
      if (session.phase === "signed_in" && !tags) {
        eventRows = items;
        saveFeedSoon();
      }
    },
    async atSpace(id) {
      let items: CoreItemView[];
      if (session.phase === "signed_in") {
        ({ items } = await core<{ items: CoreItemView[] }>("events_at_space", { space: id }));
      } else {
        const catalog = await publicCatalog<{ events: CoreItemView[]; community_events: CoreItemView[] }>(`events?space=${encodeURIComponent(id)}`);
        items = [...catalog.events, ...catalog.community_events];
      }
      return items.map(toEvent).filter((event): event is EventItem => !!event);
    },
    async similar({ title, startsAt, point }) {
      let items: CoreItemView[];
      if (session.phase === "signed_in") {
        ({ items } = await core<{ items: CoreItemView[] }>("events_similar", {
          title, ...(startsAt ? { starts_at: startsAt } : {}), ...(point ?? {}),
        }));
      } else {
        const query = new URLSearchParams({ q: title, ...(startsAt ? { starts_at: startsAt } : {}),
          ...(point ? { lat_e6: String(point.lat_e6), lon_e6: String(point.lon_e6) } : {}) });
        ({ events: items } = await publicCatalog<{ events: CoreItemView[] }>(`events/similar?${query}`));
      }
      return items.map(toEvent).filter((e): e is EventItem => !!e);
    },
    // A conference's programme (docs/specs/conference-schedules.md): the server's, never a built-in copy.
    async schedule(id) {
      const response = session.phase === "signed_in"
        ? await core<{ conference: ConferenceWire; sessions: CoreItemView[] }>("event_schedule", { id })
        : await publicCatalog<{ conference: ConferenceWire; sessions: CoreItemView[] }>(`events/${encodeURIComponent(id)}/schedule`);
      const sessions = response.sessions.map(toEvent).filter((e): e is EventItem => !!e);
      return { conference: toConference(response.conference), sessions };
    },
    async search(query) {
      let items: CoreItemView[];
      if (session.phase === "signed_in") {
        ({ items } = await core<{ items: CoreItemView[] }>("events_search", { q: query, limit: 50 }));
      } else {
        const found = await publicCatalog<{ results?: CoreItemView[]; events?: CoreItemView[] } | CoreItemView[]>(`events/search?q=${encodeURIComponent(query)}&limit=50`);
        items = Array.isArray(found) ? found : found.results ?? found.events ?? [];
      }
      return items.map(toEvent).filter((e): e is EventItem => !!e);
    },
    async get(id) {
      const view = session.phase === "signed_in"
        ? await core<CoreItemView>("event_get", { id }).catch(() => null)
        : await publicCatalog<CoreItemView>(`events/${encodeURIComponent(id)}`).catch(() => null);
      return view ? toEvent(view) : null;
    },
    async save(save, progress) {
      const result = await saveItem("event", save, progress);
      if (result.status !== "blocked") {
        await realBackend.events!.refresh().catch(() => {});
        if (!demo.events.some((event) => event.id === result.id)) {
          const view = await core<CoreItemView>("event_get", { id: result.id }).catch(() => null);
          const event = view && toEvent(view);
          if (view && event) {
            eventRows = [view, ...eventRows.filter((item) => item.id !== result.id)];
            demo.events = [event, ...demo.events.filter((item) => item.id !== result.id)];
            saveFeedSoon();
          }
        }
      }
      return result;
    },
    async remove(id) {
      await core("item_delete", { id });
      forgetRemoteMedia(id);
      demo.events = demo.events.filter((event) => event.id !== id);
    },
    async join(id, joined) {
      if (session.phase !== "signed_in") return rememberGuestJoin("listings", id, joined);
      const settings = await core<MarkedPreferences>("listing_join", { id, joined });
      applyMarked(settings);
      const row = eventRows.find((item) => item.id === id);
      if (row) { row.joined = joined; if (joined) row.interested = false; }
      saveFeedSoon();
    },
    // Interested never reaches the server: a member event's sign-up goes, the mark stays private.
    async interest(id, interested, listing) {
      const settings = interested && !listing
        ? (await core("event_rsvp", { id, status: "interested" }), await core<MarkedPreferences>("preferences"))
        : await core<MarkedPreferences>("event_mark", { id, mark: interested ? "interested" : null });
      applyMarked(settings);
      const event = demo.events.find((entry) => entry.id === id);
      if (event && interested && event.rsvp?.mine) { event.rsvp = { ...event.rsvp, going: event.rsvp.mine === "going" ? event.rsvp.going - 1 : event.rsvp.going, mine: null }; }
      const row = eventRows.find((item) => item.id === id);
      if (row) { row.interested = interested; if (interested) { row.joined = false; if (row.rsvp) row.rsvp = { ...row.rsvp, mine: null }; } }
      demo.events = [...demo.events];
      saveFeedSoon();
    },
    audience: {
      async get() { return applyAudience((await core<MarkedPreferences>("preferences")).event_audience); },
      async set(audience) { return applyAudience((await core<MarkedPreferences>("event_audience", { audience })).event_audience); },
    },
    async rsvp(id, status) {
      // A guest's device registers with the server at the first event of a member.
      await connectDevice("event");
      const rsvp = await core<CoreItemView["rsvp"]>(status ? "event_rsvp" : "event_leave", status ? { id, status } : { id });
      if (session.phase !== "signed_in") rememberGuestJoin("events", id, status === "going");
      await applyRsvp(id, rsvp);
    },
    // The answers are sealed to the host inside the core; the server stores ciphertext.
    async signup(id, answers) {
      await connectDevice("event");
      const rsvp = await core<CoreItemView["rsvp"]>("event_signup", { id, answers });
      if (session.phase !== "signed_in") rememberGuestJoin("events", id, true);
      await applyRsvp(id, rsvp);
    },
    async attendees(id) {
      const { attendees } = await core<{ attendees: { id: string; username: string; status: "going" | "interested"; approval?: EventAttendee["approval"]; answers?: Record<string, string> | null; answers_unreadable?: boolean; guest?: boolean; updated_at?: string }[] }>("event_attendees", { id });
      return attendees.map((a) => ({
        id: personId(a.id), name: displayName(a.id, a.username), status: a.status, approval: a.approval ?? "none", guest: a.guest, at: a.updated_at,
        ...(a.answers ? { answers: a.answers } : {}), ...(a.answers_unreadable ? { answersUnreadable: true } : {}),
      }));
    },
    async decide(id, person, decision) {
      const account = person.startsWith(AUTHOR_PREFIX) ? person.slice(AUTHOR_PREFIX.length) : person;
      await core("event_decide", { id, account, decision });
      await realBackend.events!.refresh().catch(() => {});
    },
    async decideAll(id, people, decision, who) {
      const accounts = people.map((person) => person.startsWith(AUTHOR_PREFIX) ? person.slice(AUTHOR_PREFIX.length) : person);
      const { joining } = await core<{ joining: CoreJoining }>("event_decide_all", { id, accounts, decision, ...(who ? { who } : {}) });
      await realBackend.events!.refresh().catch(() => {});
      return toJoining(joining);
    },
    joining: {
      get: async (id) => toJoining(await core<CoreJoining>("event_joining", { id })),
      set: async (id, who) => toJoining(await core<CoreJoining>("event_joining", { id, who })),
    },
    ics: (id) => core<{ ics: string; filename: string }>("event_ics", { id }),
    async notices() {
      const { notices } = await core<{ notices: { id: string; post_id: string; kind: ItemNotice["kind"]; title: string | null; created_at: string; seen: boolean; count?: number | null }[] }>("item_notices");
      return notices.map((n) => ({ id: n.id, postId: n.post_id, kind: n.kind, title: n.title, createdAt: n.created_at, seen: n.seen, ...(n.count ? { count: n.count } : {}) }));
    },
    async seen(ids) {
      await core("item_notices_seen", { ids });
    },
    linkHost,
    async report(id, reason, note) {
      await core("report", { kind: "post", id, reason, note });
      demo.events = demo.events.filter((event) => event.id !== id);
    },
  },
  projects: {
    async of(person) {
      const author = person === "me" ? "me" : person.startsWith(AUTHOR_PREFIX) ? person.slice(AUTHOR_PREFIX.length) : undefined;
      if (!author) return [];
      const { items } = await core<{ items: CoreItemView[] }>("author_items", { id: author, kind: "project" });
      return items.map(rememberProject).filter((p): p is Project => !!p);
    },
    // One project by id (a project page opened from a link or after a reload).
    async get(id) {
      if (session.phase !== "signed_in") return null;
      return rememberProject(await core<CoreItemView>("item_get", { id }));
    },
    save: (save, progress) => saveItem("project", save, progress),
    async remove(id) {
      await core("item_delete", { id });
      forgetRemoteMedia(id);
      itemProjects.delete(id);
    },
    async report(id, reason, note) {
      await core("report", { kind: "post", id, reason, note });
      itemProjects.delete(id);
    },
  },
  spaces: {
    async refresh() {
      const version = spaceCatalogVersion;
      const signedIn = session.phase === "signed_in";
      type Spaces = { spaces: SpaceRow[] };
      // Open directories list thousands of places: the 500 nearest to the reader's city.
      const point = await cityPoint(circleContext(demo.me).city).catch(() => undefined);
      const near = point ? { lat: point.latitude, lon: point.longitude } : undefined;
      const { spaces } = session.phase === "signed_in"
        ? await core<Spaces>("spaces", { ...near, limit: 500 })
        : await publicCatalog<Spaces>(`spaces?limit=500${near ? `&lat=${near.lat.toFixed(5)}&lon=${near.lon.toFixed(5)}` : ""}`);
      if (version !== spaceCatalogVersion) return;
      // Signed in or out meanwhile: the other list counts, so ask again. The app merely finishing its
      // start changes nothing about the public list (dropping it left visitors without any space).
      if (signedIn !== (session.phase === "signed_in")) return realBackend.spaces!.refresh();
      demo.spaces = spaces.map(toSpace);
      if (session.phase === "signed_in") {
        spaceRows = spaces;
        saveFeedSoon();
      }
    },
    async create(space) {
      const saved = await core<{ space: SpaceRow }>("space_create", { ...space, save_to_account: true });
      return rememberSpace(saved.space);
    },
    async update(id, space) {
      const saved = await core<{ space: SpaceRow }>("space_update", { id, space });
      return rememberSpace(saved.space);
    },
    async save(id, saved) {
      await core("space_save", { id, saved });
      await realBackend.spaces!.refresh();
    },
  },
  refreshPeople: refreshConnections,
  follow: async (id, following) => {
    await core("follow", { id: id.slice(AUTHOR_PREFIX.length), following });
    await refreshConnections();
  },
  disconnect: async (id) => {
    await core("disconnect", { id: id.slice(AUTHOR_PREFIX.length) });
    await refreshConnections();
    await refreshFeed();
  },
  requestConnection: async (id) => {
    await core("connection_request", { id: id.slice(AUTHOR_PREFIX.length) });
    const { outgoing } = await socialSource.requests();
    social.outgoing = outgoing;
  },
  setClose: async (id, close) => {
    await core("connection_close", { id: id.slice(AUTHOR_PREFIX.length), close });
    await refreshConnections();
  },
  ensureIdentity: ensureGuestIdentity,
  readAiProvenance: (file, signal) =>
    core<import("./media-provenance").AiProvenance | undefined>("media_provenance", { file }, undefined, { signal }),
  canAttachFiles: sendsFiles,
  canCreateGroups: () => session.phase === "signed_in",
  async planLimits() {
    if (!withCore()) return {};
    const limits = await core<{ free?: boolean; group_members?: number; file_bytes?: number; plus?: { group_members?: number; file_bytes?: number } }>("my_limits");
    return { free: limits.free, groupMembers: limits.group_members, plusGroupMembers: limits.plus?.group_members,
      fileBytes: limits.file_bytes, plusFileBytes: limits.plus?.file_bytes };
  },
  profileImages,
  profilePictures,
  profileBackgrounds,
  interests,
  checkUsername: (name) => core<{ valid: boolean; available: boolean; suggestions: string[] }>("username_check", { username: name }),
  removalRequest: ({ about, target, reason, explanation, email, goodFaith }) =>
    core<RemovalReceipt>(target ? "catalog_removal_request" : "removal_request", {
      about, target, reason, explanation, email, good_faith: goodFaith,
    }),
  shortLinks: {
    // Needs the core op `short_link_create` (POST /short-links {kind, id} -> {code}); the lookup is public.
    async create(kind, id) { return (await core<{ code: string }>("short_link_create", { kind, id })).code; },
    resolve: (code) => fetchShortLink(code),
  },
  canSearchPeople: () => session.phase === "signed_in" && session.peopleSearchAllowed,
  async searchPeople(query) {
    if (!realBackend.canSearchPeople?.()) return [];
    const { people } = await core<{ people: CorePerson[] }>("people", { query });
    return people.filter((person) => personId(person.id) !== "me").map(displayPerson);
  },
  async privateProfile(token, key) {
    await connectDevice("connect");
    const { owner_id, shared } = await core<{ owner_id: string; shared: SharedProfile }>("private_profile_fetch", { token, key });
    const draft = sharedToDraft(shared);
    return { personId: personId(owner_id), name: draft.name ?? shared.username ?? "", draft };
  },
  homeAddress: {
    async get() {
      const view = await core<HomeAddressView>("home_address");
      applyOwnHome(view);
      return view;
    },
    async set(address, visibility) {
      const view = await core<HomeAddressView>("home_address_set", { address, visibility });
      applyOwnHome(view);
      return view;
    },
  },
  filterDetails: {
    async load() {
      // Waits for the session; false: nobody is signed in and no guest identity exists yet.
      if (!await hasOwnDetails(session)) return;
      const account = session.status?.account;
      const [fields, me, { shared }] = await Promise.all([
        session.phase === "signed_in" ? core<PublicProfileFields>("public_profile") : null,
        session.phase === "signed_in" ? core<{ account?: { interests?: CorePerson["interests"] } }>("me") : null,
        core<{ shared?: SharedProfile }>("profile"),
      ]);
      if (session.status?.account?.id !== account?.id) throw new Error("account_changed");
      if (fields) applyPublicProfile(fields);
      if (me) demo.me.interests = fromWire(me.account?.interests);
      demo.me.privateInterests = fromWire(shared?.interests);
      demo.me.privateFilterProfile = shared?.filter_profile ?? undefined;
    },
  },
  sharedProfile: {
    async get() {
      return (await core<{ shared?: SharedProfile }>("profile")).shared ?? {};
    },
    async set(shared) {
      await ensureGuestIdentity("share");
      return (await core<{ shared?: SharedProfile }>("profile_shared_set", { shared })).shared ?? {};
    },
    async setFilterProfile(field, value) {
      await ensureGuestIdentity("share");
      const { shared } = await core<{ shared?: SharedProfile }>("profile_private_filter_set", { field, value });
      demo.me.privateFilterProfile = shared?.filter_profile ?? undefined;
    },
    async setName(name) {
      await ensureGuestIdentity("share");
      const shared = (await core<{ shared?: SharedProfile }>("profile_private_name_set", { name })).shared ?? {};
      demo.me.privateName = shared.name?.trim() || name.trim() || undefined;
      setLocalName(shared.name ?? "");
      applyGuestMe();
      return shared;
    },
  },
  invites: {
    available: () => session.phase === "signed_in",
    async contactLink(id) {
      const link = await core<{ token: string; fingerprint: string }>("contact_invite_create", { contact_id: id });
      return inviteUrl({ token: link.token, fingerprint: link.fingerprint, forContact: true });
    },
    async revokeContact(id) {
      await core("contact_invite_revoke_for_contact", { contact_id: id });
    },
    async inspectContact(link) {
      const result = await core<{ name?: string; photo?: { id: string; version: number } }>(
        "contact_invite_inspect", { token: link.token, fingerprint: link.fingerprint },
      );
      return { name: result.name, photo: publicPhotoUrl(result.photo?.id, result.photo?.version) };
    },
    async redeemContact(link) {
      await core("contact_invite_redeem", { token: link.token, fingerprint: link.fingerprint });
      await refreshConnections();
      void pollSocial();
    },
    async reject(id) {
      await core("connection_reject", { id });
      social.incoming = social.incoming.filter((request) => request.id !== id);
    },
    async restore(id) {
      await core("connection_restore", { id });
      await pollSocial();
    },
    async rejected() {
      return (await core<CoreRequest[]>("connection_requests", { rejected: true })).map(requestView);
    },
    async email() {
      return emailView(await core<CoreEmail>("email_settings"));
    },
    async setEmail(on) {
      return emailView(await core<CoreEmail>("email_settings_set", { connection_requests: on }));
    },
  },
  profileLinks: {
    available: () => session.phase === "signed_in",
    async own(reset = false) {
      return profileLinkUrl(await core<{ id: string; code: string; fingerprint: string }>("profile_link", { reset }));
    },
    async chat(id, link) {
      // A visitor without an identity gets a guest identity now (name and consent came first).
      await connectDevice("chat");
      const existing = demo.conversations.find((chat) => !chat.group && !chat.request && chat.personIds.length === 1 && chat.personIds[0] === id);
      const started = await core<{ chat_id: string }>("profile_link_chat", {
        code: link.code,
        owner_id: link.ownerId ?? id.slice(AUTHOR_PREFIX.length),
        fingerprint: link.fingerprint,
        existing: existing?.id ?? "",
      });
      await applyChat(await chatInfo(started.chat_id));
      return started.chat_id;
    },
    async met(id) {
      await core("profile_link_met", { peer_id: id.slice(AUTHOR_PREFIX.length) });
    },
  },
  location: {
    // Names only, end-to-end encrypted for people you've met (docs/specs/people-location.md).
    async set(location) {
      if (!session.status?.signed_in) return;
      await core("profile_location_set", { location });
    },
  },
  connectionCodes: {
    async create() {
      await connectDevice("share");
      const code = await core<{ token: string; refresh_in_ms: number; profile_key?: string | null }>("connection_code");
      // Only an account has a username for the QR text; a guest's name stays in the encrypted
      // private profile (the QR's key opens it), never in the QR in clear text.
      // A code made on the device (v2) names nobody: no username beside it either
      // (docs/specs/offline-qr.md). Old server codes keep it for scanners of earlier releases.
      const username = code.token.startsWith("v1.") && session.phase === "signed_in" ? session.status?.account?.username ?? "" : "";
      return { ...code, username };
    },
    instant() {
      const qr = qrWorker;
      if (!qr) return Promise.resolve(null);
      const id = ++qrSeq;
      return new Promise<QrCodes | null>((resolve) => {
        qrWaits.set(id, resolve);
        qr.postMessage({ id, nowMs: Date.now(), count: 8 });
      });
    },
    refreshMaterial() {
      if (worker) void core("qr_material_push").catch(() => {});
    },
    async local() {
      await startRealBackend();
      try {
        return await core<{ token: string; refresh_in_ms: number; profile_key?: string | null; upcoming: { token: string; starts_at_ms: number; ends_at_ms: number }[] }>("qr_code_local");
      } catch (error) {
        // No key yet (never online since this release) or the key expired: `create` online.
        if (/qr_key_(missing|expired)/.test((error as Error).message)) return null;
        throw error;
      }
    },
    async preview({ token, key, username }) {
      // Asked by the page itself, for `/connect` before anything else loaded (connect-claim.ts); the
      // core checks the answer against the code and opens it.
      const claimed = await claimCode(token);
      // An older tab may still have the device open: then the core here can't open the profile.
      await claimDevice(true);
      const { ticket, peer, shared } = await core<{ ticket: string; peer: CorePerson; shared: SharedProfile | null }>("connection_preview", { token, key, claimed });
      if (session.status?.account?.id === peer.id) throw new Error("own_connection_code");
      const draft = shared ? sharedToDraft(shared) : {};
      return {
        ticket, peer, hasSharedProfile: shared !== null,
        draft: { ...emptyDraft(), ...draft, name: draft.name || username || peer.username || t("onboarding.someoneNearby"),
          accounts: [profileLinkAccount(personId(peer.id)), ...(draft.accounts ?? [])] },
      };
    },
    async saveScannedContact(draft, hasSharedProfile) {
      await claimDevice();
      if (session.phase === "signed_out") await core("guest_start");
      await refreshContacts();
      const peer = draft.accounts.find(({ kind }) => kind === PROFILE_LINK);
      const existing = peer ? privateRecordFor(peer.raw, demo.contacts) : undefined;
      if (existing && !hasSharedProfile) return existing;
      const form = toCoreForm(draft);
      const saved = existing
        ? await core<CoreContact>("contact_refresh_shared", { id: existing.id, accounts: form.accounts })
        : await core<CoreContact>("contact_save", { form }, await draft.photo?.arrayBuffer());
      await refreshContacts();
      return demo.contacts.find(({ id }) => id === saved.id) ?? toSavedContact(saved);
    },
    async redeem(ticket, token, peer) {
      await patiently(token, () => connectDevice("connect"));
      // Asking twice is safe: a ticket connects one person, who gets the same answer again.
      await patiently(token, () => core("connection_redeem", { ticket, token, peer }));
      rememberPerson(peer);
      await patiently(token, () => refreshConnections());
      void pollSocial();
    },
    async sharePlace(peer, place) {
      await core("meeting_place_share", { peer_id: peer, place });
    },
    async scan(token) {
      await connectDevice("connect");
      const { peer, state } = await core<{ peer: CorePerson; state: string }>("connection_scan", { token });
      // Record the outgoing request right away, so a quick accept still shows its banner.
      void pollSocial();
      return { id: personId(peer.id), name: peerName(peer), pending: state === "pending" };
    },
    async requests() {
      if (session.phase !== "signed_in" && !session.status?.guest_online) return [];
      await refreshConnections();
      return (await socialSource.requests()).incoming.map(({ id, name }) => ({ id, name }));
    },
    async accept(id) {
      await core("connection_accept", { id });
      social.incoming = social.incoming.filter((request) => request.id !== id);
      await socialSource.names().catch(() => {});
      await refreshConnections();
      await refreshChats();
    },
    async cancel(id) {
      await core("connection_request_cancel", { id });
      social.outgoing = social.outgoing.filter((request) => request.id !== id);
    },
    async remind(id) {
      await core("connection_request_remind", { id });
    },
    async decline(id) {
      await core("connection_decline", { id });
      social.incoming = social.incoming.filter((request) => request.id !== id);
    },
  },
  // Check-ins (docs/specs/check-ins.md): events on the server, spaces only in sealed peer cards.
  checkins: {
    async own() {
      const [event, space] = await Promise.all([
        core<{ checkin: { event_id: string; ends_at: string } | null }>("event_checkin_own"),
        core<{ checkin: CoreSpaceCheckin | null }>("space_checkin_own"),
      ]);
      return { event: event.checkin ? { eventId: event.checkin.event_id, endsAt: event.checkin.ends_at } : null,
        space: space.checkin ? fromCoreSpaceCheckin(space.checkin) : null };
    },
    async checkInEvent(event) {
      const out = await core<{ event_id: string; ends_at: string }>("event_checkin", { id: event.id, ...windowOf(event) });
      return { eventId: out.event_id, endsAt: out.ends_at };
    },
    async checkOutEvent(eventId) { await core("event_checkout", { id: eventId }); },
    async here(eventId) {
      const out = await core<{ people: (DirectoryEntry & { met: boolean })[]; count: number }>("event_checkins", { id: eventId });
      return { count: out.count, people: out.people.map((entry) => ({ ...directoryPerson(entry, "account"), met: entry.met })) };
    },
    async checkInSpace(space, audience, notify) {
      const out = await core<{ checkin: CoreSpaceCheckin }>("space_checkin", { space: space.id, title: space.title, audience, notify });
      return fromCoreSpaceCheckin(out.checkin);
    },
    async checkOutSpace() { await core("space_checkout"); },
    settings: () => core<CheckinSettings>("checkin_settings"),
    setSettings: (change) => core<CheckinSettings>("checkin_settings_set", { change }),
    async endAll() { await core("checkins_end_all"); },
  },
  // The public People directory and message requests (docs/specs/message-requests.md).
  directory: {
    page: (near, offset) => core<DirectoryPage>("directory", { near, offset }),
    person: (id) => core<import("../public-directory").DirectoryEntry>("directory_person", { id }),
  },
  publicProfile: {
    get: () => core<PublicProfileFields>("public_profile"),
    async set(fields) {
      // Saving public People filter fields used to store a copy of the city with them, and everyone
      // gets those fields: a city that is removed or changed must not stay there.
      const change = { ...fields };
      if ("city" in change && change.filter_profile === undefined) {
        const now = await core<PublicProfileFields>("public_profile");
        const next = change.city?.trim() || null;
        if (now.filter_profile?.city && (!next || next !== now.city)) {
          const { city: _copy, ...rest } = now.filter_profile;
          change.filter_profile = Object.keys(rest).length ? rest : null;
        }
      }
      const saved = await core<PublicProfileFields>("public_profile_set", change);
      applyPublicProfile(saved);
      return saved;
    },
  },
  discovery: {
    get: () => core<DiscoverySettings>("discovery_settings"),
    set: (settings) => core<DiscoverySettings>("discovery_settings_set", settings),
  },
  messageRequests: {
    async send(id, text, pictureReply) {
      const r = await core<{ id: string; state: string }>("message_request_send", { recipient_id: id.slice(AUTHOR_PREFIX.length), text,
        ...(pictureReply ? { picture_reply: wirePictureReply(pictureReply) } : {}) });
      void pollSocial();
      return r;
    },
    async accept(id) {
      const { chat_id } = await core<{ chat_id: string }>("message_request_accept", { id });
      await applyChat(await chatInfo(chat_id));
      social.messageIncoming = social.messageIncoming.filter((request) => request.id !== id);
      return chat_id;
    },
    async decline(id) {
      await core("message_request_decline", { id });
      social.messageIncoming = social.messageIncoming.filter((request) => request.id !== id);
    },
    async restore(id) {
      await core("message_request_restore", { id });
      await pollSocial();
    },
    declined: async () => (await messageRequestList(true)).incoming,
  },
  async block(id) {
    await core("block", { id: id.slice(AUTHOR_PREFIX.length) });
  },
  async unblock(id) {
    await core("unblock", { id: id.slice(AUTHOR_PREFIX.length) });
  },
  async setDisappearing(chatId, seconds) {
    await core("set_chat_disappearing", { chat: chatId, seconds });
    await readChat(chatId);
    await readDisappearing(chatId);
  },
  chats: {
    refresh: () => refreshChats().then(() => {}),
    async ready(id) {
      const result = await core<{ pending?: string[] }>("chats_enrol", { ids: [id] });
      markEnrolling([id], result.pending);
      return !result.pending?.includes(id);
    },
    async create(id) {
      // One-to-one only: a group with just this person in it is not their chat.
      // A chat for a first message (request-chats.ts, scan-chats.ts) exists on this device only.
      const existing = demo.conversations.find((chat) => !chat.group && !chat.request && chat.personIds.length === 1 && chat.personIds[0] === id);
      if (existing) return existing.id;
      const { id: chatId } = await core<{ id: string }>("chat_create", { peer_id: id.slice(AUTHOR_PREFIX.length) });
      await applyChat(await chatInfo(chatId));
      return chatId;
    },
    groups: realGroups,
    async clear(id) {
      await core("chat_clear", { id });
      await readChat(id);
    },
    async remove(id) {
      deleting.set(id, Date.now());
      leaving.add(id);
      try {
        await core("chat_delete", { id });
      } catch (error) {
        deleting.delete(id);
        leaving.delete(id);
        throw error;
      }
      demo.conversations = demo.conversations.filter((chat) => chat.id !== id);
      // The core removed the chat's manual reminder from the synced record.
      await refreshReminders().catch(() => {});
    },
    // Mutes are kept on the server (`chat_mute`), so every device and the push sender agree.
    async mute(id, until) {
      if (session.phase !== "signed_in") return;
      await core("chat_mute", { id, until });
    },
    readLocal: readLocalChat,
    read: readChat,
    async page(id, query) {
      const chat = demo.conversations.find(entry => entry.id === id);
      if (!chat) return [];
      const list = await localMessagePage({ id, ...query });
      return chatMessagesFrom(list, chat);
    },
    async shareSummary(chatId, summary) {
      if ("call" in summary) {
        await core("call_summary_record", { chat_id: chatId, call_id: summary.call, bullets: [summary.text], model: summary.model, again: summary.again });
      } else {
        await core("message_summary_record", { chat_id: chatId, target: summary.target, part: summary.part, text: summary.text, model: summary.model, again: summary.again });
      }
      await readChat(chatId);
    },
    async send(id, text, file, replyTo, preview, mentions, messageId, signal, pictureReply, shared, place) {
      // Guests send files only where the plans allow it (the server checks as well).
      if (file && !sendsFiles()) throw new Error("account_required");
      if (file && file.size > 4 * 1024 * 1024) throw new Error("The attachment is larger than 4 MiB.");
      // Mentions go only inside the encrypted message (docs/specs/chat-mentions.md).
      const wireMentions = !file && mentions?.length
        ? mentions.map((m) => ({ kind: m.kind, id: m.id, name: m.name, starts_at: m.startsAt, area: m.area })) : undefined;
      await core("chat_send", { id, text, filename: file?.name, reply_to: replyTo, link_preview: preview, mentions: wireMentions, message_id: messageId,
        // A shared post, event, space or project: only inside the encrypted message.
        ...(place && !file ? { place } : {}),
        ...(shared && !file ? { shared: wireShared(shared) } : {}),
        ...(pictureReply && !file ? { picture_reply: wirePictureReply(pictureReply) } : {}) }, await file?.arrayBuffer(), { signal });
      // You replied: the wait ends here at once (the server agrees on the next refresh), and the
      // core has ended this chat's manual reminder on every device.
      const chat = demo.conversations.find((entry) => entry.id === id);
      if (chat) {
        chat.waitingSince = null;
        if (session.phase === "signed_in" && chat.reminder) {
          chat.reminder = null;
          delete reminderWakes[id];
        }
      }
    },
    async messageAction(id, action) {
      // Read-only sessions project unopened, closed and timed media from the durable journal
      // and the current clock. An active view-once attachment lives only in the writer.
      const policy = action.kind === "open_media" ? demo.conversations.find(chat => chat.id === id)
        ?.messages.find(row => row.id === action.message)?.expiry?.policy.kind : undefined;
      await core("chat_message_action", { id, action });
      if (action.kind === "open_media" && policy !== "timed") openOnceChat = id;
      if (action.kind === "close_media" && openOnceChat === id) openOnceChat = null;
      await readChat(id);
    },
    async forwardMessage(id, message, destination) {
      await core("chat_forward_message", { id, message, destination });
      await readChat(destination);
    },
    async cancelSend(id, messageId, items, submitted) {
      const queued = core<{ cancelled: boolean }>("chat_cancel_send", { id, message: messageId });
      const { cancelled } = await queued;
      if (items.length) {
        const uploads = chatUploadsFor(id);
        // A lost response can mean a recipient already has the message. Keep its remote media.
        for (const { id } of items) uploads.discard(id, submitted || !cancelled);
      }
      return cancelled;
    },
    async sendMedia(id, text, items, progress, options) {
      if (!sendsFiles()) throw new Error("account_required");
      options?.signal?.throwIfAborted();
      const uploads = chatUploadsFor(id);
      const handles = await uploads.ready(items, (p) => { if (p.stage === "uploading") progress(p.done, p.total); });
      options?.signal?.throwIfAborted();
      const sent = await core<{ id: string }>("chat_send_media", {
        id, text, expiry: options?.expiry, reply_to: options?.replyTo, message_id: options?.messageId,
        media: items.map((item, index) => item.kind === "audio"
          ? { handle: handles[index], kind: "audio", duration: item.duration ?? null, waveform: item.waveform ?? [], mime: item.mime, filename: item.filename, ...(item.pausesRemoved ? { pauses_removed: true } : {}) }
          : item.kind === "file"
          ? { handle: handles[index], kind: "file", mime: item.mime, filename: item.filename, pages: item.pages, summary: item.summary }
          : ((visual: import("../chat-media").PreparedChatMedia) => ({
            handle: handles[index], kind: visual.kind, width: visual.width, height: visual.height,
            duration: visual.duration ?? null, blur: visual.blur, filename: visual.filename,
            drawing: visual.drawing && JSON.stringify(visual.drawing),
          }))(item as import("../chat-media").PreparedChatMedia)),
      }, undefined, { signal: options?.signal, onStart: options?.onSubmit });
      uploads.consumed(items.map((item) => item.id));
      const chat = demo.conversations.find((entry) => entry.id === id);
      if (chat) chat.waitingSince = null;
      return sent.id;
    },
    async markRead(id, through) {
      await core("chat_mark_read", { id, through });
      const chat = demo.conversations.find((entry) => entry.id === id);
      if (chat) chat.deviceReadThrough = Math.max(chat.deviceReadThrough ?? 0, through);
    },
    async setReadReceipts(scope, id, on) {
      await core("read_receipts_set", { scope, id, on });
      if (id) {
        const chat = demo.conversations.find((entry) => entry.id === id);
        if (chat) await readReceipts(chat);
      }
    },
    async lastSeenSetting() {
      const view = await core<{ enabled: boolean }>("last_seen", { offset: timezoneOffset() });
      lastSeenState.enabled = view.enabled;
      return view.enabled;
    },
    async setLastSeen(on) {
      await core("last_seen_set", { on });
      await refreshLastSeen();
    },
    async readReceiptDefault() {
      return (await core<{ default: boolean }>("read_receipts_settings", {})).default;
    },
    async sendSticker(id, sticker, messageId, signal) {
      await core("chat_send", { id, text: "", sticker: { id: sticker.id, alt: sticker.alt }, message_id: messageId }, undefined, { signal });
      const chat = demo.conversations.find((entry) => entry.id === id);
      if (chat) chat.waitingSince = null;
    },
    async voiceTranscripts(chat) {
      if (session.phase !== "signed_in") return {};
      const saved = await core<Record<string, { text?: string; language?: string | null; rough?: boolean }>>("chat_transcripts", { id: chat });
      return Object.fromEntries(Object.entries(saved ?? {}).filter(([, t]) => t?.text)
        .map(([key, t]) => [key, { text: t.text!, ...(t.language ? { lang: t.language } : {}), ...(t.rough ? { rough: true } : {}) }]));
    },
    async saveVoiceTranscript(chat, message, index, transcript) {
      if (!withCore()) throw new Error("signed_out");
      await core("chat_transcript_save", { id: chat, message, index, text: transcript.text, language: transcript.lang ?? null, rough: !!transcript.rough });
      await readChat(chat);
    },
    mediaSync: {
      policy: (args) => core("media_policy", args),
      deviceSeen: () => core("media_device_seen", { native: false }),
      requested: async (item) => (await core<{ requested: boolean }>("media_requested", item)).requested,
      request: async (items) => { await core("media_request", { items }); },
      refillsApply: () => core("media_refills_apply", {}),
    },
    async media(chat, message, index, part) {
      const bytes = await core<ArrayBuffer>("chat_media", { chat, message, index, part });
      const item = demo.conversations.find((c) => c.id === chat)?.messages.find((m) => m.id === message)?.media?.[index];
      // The full file keeps its type (JPEG, WebP, PNG, MP4, the voice message's or any file's);
      // the other sizes are images.
      const type = part === "full" ? item?.mime ?? (item?.kind === "video" ? "video/mp4" : item?.kind === "image" ? "image/jpeg" : "application/octet-stream") : "image/jpeg";
      return new Blob([bytes], { type });
    },
    async download(chat, message, name) {
      const bytes = await core<ArrayBuffer>("chat_file", { chat, message });
      const href = URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" }));
      const link = document.createElement("a");
      link.href = href;
      link.download = name;
      link.click();
      setTimeout(() => URL.revokeObjectURL(href), 1000);
    },
  },
};

// ---- GDPR: export and deletion --------------------------------------------------------

let deletePasskey: Options | null = null;
let wiping = false;
/** Stop the core so its databases can be deleted. */
export function stopCore() {
  closePageReader();
  stopSyncLoop();
  forgetProfileImages();
  void clearOwnPhotos();
  cancelFeedSave();
  void import("../calls/real").then(({ stopRealCalls }) => stopRealCalls());
  stopSocial();
  worker?.terminate();
  worker = null;
  closeQrWorker();
  for (const [, w] of waiting) w.reject(new Error("core_stopped"));
  waiting.clear();
}
async function deletedElsewhere() {
  if (wiping) return;
  wiping = true;
  saverStop?.();
  stopCore();
  const { wipeDevice } = await import("../privacy/device-data");
  await wipeDevice();
  location.assign("/?deleted=elsewhere");
}
const privacy: NonNullable<Backend["privacy"]> = {
  hasServerIdentity: () => !!session.status?.signed_in && (!session.status.anonymous || !!session.status.guest_online),
  async checkServerIdentity() {
    await startRealBackend();
    const status = await core<CoreStatus>("status");
    return status.signed_in && (!status.anonymous || !!status.guest_online);
  },
  server: {
    fetch: () => core("export_server"),
    postMedia: async (post, index) => new Blob([await core<ArrayBuffer>("post_media", { post, index, part: "full" })]),
    contactPhoto: async (id) => new Blob([await core<ArrayBuffer>("photo", { id })], { type: "image/jpeg" }),
  },
  async deleteOptions() {
    const options = await core<{ kind: "guest" | "account"; methods: ("confirm" | "passkey" | "authenticator" | "email")[]; passkey?: Options | null; email?: string | null }>("delete_options");
    deletePasskey = options.passkey ?? null;
    return { kind: options.kind, methods: options.methods, email: options.email };
  },
  sendDeleteCode: () => core("delete_email_code"),
  async deleteAccount(reauth) {
    let args: object = {};
    if (reauth?.method === "passkey") {
      if (!deletePasskey) throw new Error("passkey_unavailable");
      const assertion = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(deletePasskey.options) })) as PublicKeyCredential | null;
      if (!assertion) throw new Error("passkey_cancelled");
      args = { method: "passkey", passkey: { challenge_id: deletePasskey.challenge_id, credential: credentialJson(assertion) } };
    } else if (reauth) args = reauth;
    // A guest that never went online has nothing on the server: only this device is wiped.
    const online = await privacy.checkServerIdentity();
    wiping = true;
    if (online) {
      try {
        await core("delete_account", args);
      } catch (error) {
        wiping = false;
        throw error;
      }
    }
    // The worker holds the device database open; stop it so the wipe can delete it.
    saverStop?.();
    stopCore();
  },
};

/** Signed out from another device (docs/specs/account-security.md): clear this one like a deletion. */
let signingOut = false;
async function signedOutElsewhere() {
  if (wiping || signingOut) return;
  signingOut = true;
  saverStop?.();
  stopCore();
  const { wipeDevice } = await import("../privacy/device-data");
  await wipeDevice();
  location.assign("/?signed-out=elsewhere");
}
/** Device-owned chat history through the core (docs/specs/chat-history.md). */
interface CoreBackupStatus {
  backup: { size: number; published_at: string; with_media?: boolean; total_bytes?: number; media?: { count: number; bytes: number } } | null;
  local_at: number | null; has_key: boolean; cloud_on: boolean; limits: { messages: number; media: number };
}
const backupStatus = (s: CoreBackupStatus): import("./types").HistoryBackupStatus => ({
  cloud: s.backup ? { at: Date.parse(s.backup.published_at), bytes: s.backup.total_bytes ?? s.backup.size, media: s.backup.media } : null,
  cloudOn: s.cloud_on || !!s.backup, localAt: s.local_at ?? null, hasKey: s.has_key, limit: s.limits.messages,
  withMedia: !!s.backup?.with_media, mediaLimit: s.limits.media,
});
type CoreTransfer = { status: string; code?: string; messages?: number };
function ownTransfer(t: CoreTransfer): import("./types").OwnHistoryTransfer {
  if (t.status === "requested" || t.status === "approved") return { status: "requested", code: t.code ?? "" };
  if (t.status === "declined") return { status: "declined", code: t.code ?? "" };
  if (t.status === "complete" || t.status === "imported") return { status: "complete", messages: t.messages ?? 0 };
  return { status: t.status === "expired" ? "expired" : "none" };
}
const history: import("./types").HistoryBackend = {
  status: async () => backupStatus(await core<CoreBackupStatus>("chat_backup_status")),
  recoveryKey: (create) => core<{ key: string; created: boolean }>("chat_backup_key", { create }),
  async backupFile() {
    const bytes = await core<ArrayBuffer>("chat_backup_file");
    return new Blob([bytes], { type: "application/octet-stream" });
  },
  async backupSaved() {
    await core("chat_backup_saved");
    return history.status();
  },
  async cloudUpload(withMedia) {
    // A browser adds no files of its own (it keeps photo previews only); the backup keeps the
    // photos and files the apps added.
    await core("chat_backup_upload", withMedia === undefined ? {} : { with_media: withMedia });
    return history.status();
  },
  async cloudOff() {
    await core("chat_backup_cloud_off");
    return history.status();
  },
  async restoreFile(file, key) {
    return (await core<{ restored: number }>("chat_backup_restore", { key: key.trim() }, await file.arrayBuffer())).restored;
  },
  async restoreCloud(key) {
    return (await core<{ restored: number }>("chat_backup_restore_cloud", { key: key.trim() })).restored;
  },
  async transferRequests() {
    const list = await core<{ id: string; platform: string; code: string; created_at: string }[]>("history_transfer_requests");
    return list.map((r) => ({ id: r.id, platform: r.platform, code: r.code, createdAt: Date.parse(r.created_at) }));
  },
  approveTransfer: async (id) => { await core("history_transfer_approve", { id }); },
  declineTransfer: async (id) => { await core("history_transfer_decline", { id }); },
  requestTransfer: async () => ownTransfer(await core<CoreTransfer>("history_transfer_request")),
  // The worker commits the import, then tells the server it may delete the transfer.
  transferStatus: async () => ownTransfer(await core<CoreTransfer>("history_transfer_import")),
  cancelTransfer: async () => { await core("history_transfer_cancel"); },
};

let securityPasskey: Options | null = null;
/** Settings → Account through the core (docs/specs/account-changes.md). */
const ownAccount: NonNullable<Backend["account"]> = {
  email: async () => session.status?.email ?? null,
  checkUsername: (username) => core("username_check", { username }),
  async changeUsername(username) {
    await core("username_change", { username });
    const status = await core<CoreStatus>("status");
    session.status = status;
    const shown = status.account?.username ?? username;
    // The username stands in for the name only while there is no private name.
    if (demo.me.name === demo.me.handle.replace(/^@/, "")) demo.me.name = shown;
    demo.me.handle = `@${shown}`;
  },
  sendEmailCode: (email) => core("email_change_code", { email }),
  async changeEmail(email, verificationId, code) {
    await core("email_change", { email, verification_id: verificationId, code });
    session.status = await core<CoreStatus>("status");
  },
  ask: ({ kind, message, email }) => core("data_request", { kind, message, email }),
};
/** Settings → Security through the core (docs/specs/account-security.md). */
const security: NonNullable<Backend["security"]> = {
  mode: () => (session.phase === "signed_in" && !session.status?.anonymous ? "account" : "guest"),
  async devices() {
    return (await core<{ devices: import("./types").SecurityDevice[] }>("security_devices")).devices;
  },
  async signOut(id) {
    await core("security_device_sign_out", { id });
  },
  async signOutOthers() {
    return (await core<{ signed_out: number }>("security_sign_out_others")).signed_out;
  },
  async useOnly(id) {
    await core("security_use_only", { id });
  },
  async reauthOptions() {
    const options = await core<{ methods: ("passkey" | "authenticator" | "email")[]; passkey?: Options | null; email?: string | null }>("security_reauth_options");
    securityPasskey = options.passkey ?? null;
    return { methods: options.methods, email: options.email };
  },
  sendReauthCode: () => core("security_reauth_email_code"),
  async reauth(proof) {
    let args: object = proof;
    if (proof.method === "passkey") {
      if (!securityPasskey) throw new Error("passkey_unavailable");
      const assertion = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(securityPasskey.options) })) as PublicKeyCredential | null;
      if (!assertion) throw new Error("passkey_cancelled");
      args = { method: "passkey", passkey: { challenge_id: securityPasskey.challenge_id, credential: credentialJson(assertion) } };
    }
    await core("security_reauth", args);
  },
  async changePassword(password) {
    await core("change_password", { password });
  },
  async recoveryKey() {
    return (await core<{ recovery_key: boolean }>("recovery_status")).recovery_key;
  },
  async createRecoveryKey() {
    return (await core<{ recovery_key: string }>("recovery_key_create")).recovery_key;
  },
  async removeRecoveryKey() {
    await core("recovery_key_remove");
  },
  addPasskey: () => enrollPasskey(),
  passkeys: () => core("passkeys"),
  async renamePasskey(id, name) {
    await core("passkey_rename", { id, name });
  },
  async removePasskey(id) {
    await core("passkey_remove", { id });
  },
  async backupCodeCount() {
    return (await core<{ count: number }>("backup_code_count")).count;
  },
  async replaceBackupCodes() {
    return (await core<{ codes: string[] }>("backup_codes_replace")).codes;
  },
  async protection() {
    const p = await core<{ second_factor: import("./types").SecondFactor; authenticator_enrolled: boolean; passkeys: number; recovery_key: boolean; created_at: string | null; has_connections: boolean; email: string | null }>("account_protection");
    return { secondFactor: p.second_factor, authenticatorEnrolled: p.authenticator_enrolled, passkeys: p.passkeys, recoveryKey: p.recovery_key, createdAt: p.created_at, hasConnections: p.has_connections, email: p.email };
  },
  async setSecondFactor(method, password) {
    await core("second_factor_set", password ? { method, password } : { method });
  },
  startAuthenticator: () => core("authenticator_start"),
  async confirmAuthenticator(code) {
    await core("authenticator_confirm", { code });
  },
};
const appLockPin: NonNullable<Backend["appLockPin"]> = {
  hash: (pin) => core("app_lock_pin_hash", { pin }),
  async verify(pin, stored) {
    return (await core<{ ok: boolean }>("app_lock_pin_verify", { pin, ...stored })).ok;
  },
  async delay(failures) {
    return (await core<{ seconds: number }>("app_lock_retry_delay", { failures })).seconds;
  },
  logOut: () => signOut(),
};

/** Start the worker, reopen this device if it has a journal, and install the real backend. */
let startup: Promise<void> | undefined;
export function startRealBackend() {
  return startup ??= initializeRealBackend();
}

function resetStores() {
  displayedConnectionRevision = undefined;
  scheduledMessages = [];
  feedRows = undefined;
  gonePosts.clear();
  demo.people = demo.people.filter((person) => !person.id.startsWith(AUTHOR_PREFIX));
  demo.conversations = [];
  demo.events = [];
  demo.spaces = [];
  demo.contacts = [];
  demo.posts = [];
}

type Started = CoreStatus & { locked_elsewhere?: boolean; restore_error?: string; timings?: { wasm_ms: number; restore_ms: number } };

async function initializeRealBackend() {
  installBackend(realBackend);
  resetStores();
  // Chats draws from this device's encrypted cache while the core loads (docs/specs/chat-list.md).
  chatListStatus.synced = false;
  void restoreChatList();
  startChatListSaver();
  // Back online (docs/specs/offline.md): chats, the feed, events and spaces refresh by themselves;
  // the newest set then replaces the sealed one.
  onReconnect(() => {
    if (session.phase !== "signed_in") return;
    void pollSocial().catch(() => {});
    void refreshScheduledMessages().catch(() => {});
    void refreshFeed().catch(() => {});
    void realBackend.spaces?.refresh().catch(() => {});
  });
  setPhotoLoader(async (photoId) => {
    const [kind, id] = photoId.split(":");
    const contactId = kind === "core-background" ? `background:${id}` : id;
    const buffer = await core<ArrayBuffer>("photo", { id: contactId });
    return new Blob([buffer]);
  });
  worker = new Worker(new URL("./core.worker.ts", import.meta.url), { type: "module", name: "socialhub-core" });
  const early = takeEarlyCore();
  if (early) {
    const channel = new MessageChannel();
    worker.postMessage({ op: "early_core" }, [channel.port2]);
    void early.then((module) => channel.port1.postMessage(module));
  }
  worker.onmessage = (event: MessageEvent<{ id: number; ok: boolean; result?: unknown; error?: string; event?: string; epoch?: number; fields?: number[]; module?: WebAssembly.Module }>) => {
    if (event.data.event === "diagnostic-request") {
      if (event.data.fields) record(events.request, ...event.data.fields);
      return;
    }
    if (event.data.event === "reader_wasm" && event.data.module) {
      readerModule = event.data.module;
      pageReader?.postMessage({ module: readerModule });
      qrWorker?.postMessage({ module: readerModule });
      return;
    }
    if (event.data.event === "reader_epoch") { setReaderEpoch(event.data.epoch ?? 0); return; }
    if (event.data.event === "owner") return void (holdsLock = true);
    if (event.data.event === "passive") return becomePassive();
    const w = waiting.get(event.data.id);
    if (event.data.event === "send_ready") {
      // The worker has reached this send. A cancellation made while it was waiting
      // behind another operation can still stop it before it enters the blocking core.
      const allowed = !!w && !w.dispatch?.signal?.aborted;
      if (allowed) w.dispatch?.onStart?.();
      worker?.postMessage({ id: event.data.id, op: "send_permission", allowed });
      return;
    }
    if (!w) return;
    waiting.delete(event.data.id);
    if (event.data.ok) w.resolve(event.data.result);
    else {
      // Deleted on another device: wipe this one too (docs/specs/privacy.md).
      if (event.data.error?.includes("account_deleted")) void deletedElsewhere();
      // Signed out from another device: the core already forgot it; clear this one too.
      else if (/device_signed_out|device_verification_required/.test(event.data.error ?? "")) void signedOutElsewhere();
      // Paused, not signed out: everything here stays (docs/specs/account-security.md "One device").
      else if (isDevicePaused(event.data.error) && !devicePause.on) setDevicePaused(true);
      w.reject(new Error(event.data.error));
    }
  };
  openQrWorker(worker);
  worker.onerror = (event) => {
    closePageReader();
    session.phase = "failed";
    session.error = event.message || "core_worker_failed";
  };
  try {
    const started = await core<Started>("start");
    if (started.locked_elsewhere) {
      closePageReader();
      session.phase = "elsewhere";
      applyGuestMe();
      return;
    }
    adoptStarted(started);
  } catch (error) {
    closePageReader();
    session.phase = "failed";
    session.error = String((error as Error).message ?? error);
    settleChatList();
  }
}

function adoptStarted(started: Started) {
  session.timings = started.timings ?? session.timings;
  checkCachedAccount(started);
  void import("./language-sync").then(({ syncLanguage }) => syncLanguage(core)).catch(() => {});
  // Calls ring as soon as this device has an online identity (also a guest that goes online later).
  void import("../calls/real").then(({ startRealCalls }) =>
    startRealCalls({ core, self: () => session.status?.account?.id ?? null, refreshChat: readChat, preferences: realBackend.preferences }),
  );
  if (started.timings) console.info("[socialhub-core] wasm", started.timings);
  if (started.restore_error) notify(t("errors.savedSessionUnavailable"));
  if (started.signed_in) {
    adoptStatus(started);
    if (started.anonymous) {
      // Migration of a username-only guest, and the name read back from the private profile.
      void syncProfileName().then(applyGuestMe, () => {});
      void refreshContacts().catch(() => {});
      void Promise.all([refreshConnections(), refreshChats()]).catch((error: Error) => notify(error.message));
    }
  } else {
    session.phase = "signed_out";
    applyGuestMe();
  }
}


// ---- the chat list cache (docs/specs/chat-list.md) -------------------------------------------

/** The account the cached rows on screen belong to (null: none shown). */
let cachedAccount: string | null = null;
/** The id the cache is kept under: accounts and online guests (offline guests have no chats). */
const cacheAccount = () => session.status?.account?.id ?? null;

/** Nothing to sync (signed out, an offline guest, another tab has the device): no skeleton. */
function settleChatList() {
  dropCachedRows();
  chatListStatus.synced = true;
}
function dropCachedRows() {
  if (!chatListStatus.fromCache) return;
  chatListStatus.fromCache = false;
  cachedAccount = null;
  demo.conversations = [];
}

/** The encrypted list of the last visit, on screen until the first sync replaces it. */
async function restoreChatList() {
  const snapshot = await loadChatList();
  if (!snapshot || chatListStatus.synced || demo.conversations.length) return;
  // The core may already have opened another account, or none.
  const opened = cacheAccount();
  if ((session.phase !== "starting" && !opened) || (opened && opened !== snapshot.account)) {
    void clearChatList();
    return;
  }
  cachedAccount = snapshot.account;
  prepareReaderDirectory();
  for (const person of snapshot.people) {
    if (demo.people.some(({ id }) => id === person.id)) continue;
    const id = person.id.startsWith(AUTHOR_PREFIX) ? person.id.slice(AUTHOR_PREFIX.length) : "";
    const held = !!id && !!person.picture && !person.picturePublic;
    if (held) heldAvatars.set(id, { bytes: person.picture!, ai: !!person.pictureAi });
    if (id) knownNames.set(id, person.name);
    demo.people.push({
      id: person.id, name: person.name, handle: person.handle, location: "", tagline: "", about: "",
      avatar: held ? LOADING_AVATAR : person.picture ? blobUrl(person.picture) : "", ...(person.pictureAi ? { avatarAi: true } : {}),
      cover: "", connected: false, following: false, mutual: 0, interests: [],
    });
  }
  demo.conversations = snapshot.chats.map((chat) => {
    const { group, ...rest } = chat;
    if (!group) return { ...rest };
    const { photo, photoVersion, ...meta } = group;
    let url: string | undefined;
    if (photo) {
      url = blobUrl(photo);
      groupPhotos.set(chat.id, { version: photoVersion ?? 0, url });
    }
    return { ...rest, group: { ...meta, ...(url ? { photo: url } : {}) } };
  });
  chatListStatus.fromCache = true;
  chatListStatus.cacheMs = Math.round(performance.now());
  performance.mark("socialhub:chat-list:cache");
  console.info("[socialhub-chat-list] from cache", { ms: chatListStatus.cacheMs, chats: snapshot.chats.length });
}
const blobUrl = (bytes: Uint8Array) => URL.createObjectURL(new Blob([bytes as BlobPart], { type: "image/jpeg" }));

/** The core opened the device: cached rows of another account (or of none) go at once. */
function checkCachedAccount(started: Started) {
  const opened = started.signed_in ? started.account?.id ?? null : null;
  if (!started.signed_in || started.locked_elsewhere) {
    settleChatList();
    if (!started.signed_in && !started.locked_elsewhere) {
      void clearChatList();
      void clearFeed();
      void forgetDiscovery();
      void clearOwnPhotos();
    }
    return;
  }
  if (cachedAccount && opened !== cachedAccount) {
    dropCachedRows();
    void clearChatList();
  }
  if (opened) feedOpening = restoreFeedCache(opened).catch(() => undefined);
}

/** Small JPEGs of pictures already decrypted on this device (object URLs), by URL. */
const thumbs = new Map<string, Uint8Array | null>();
async function thumbnail(url: string | undefined): Promise<Uint8Array | undefined> {
  if (!url || !url.startsWith("blob:")) return undefined;
  if (thumbs.has(url)) return thumbs.get(url) ?? undefined;
  let bytes: Uint8Array | null = null;
  try {
    const bitmap = await createImageBitmap(await (await fetch(url)).blob());
    const scale = Math.min(1, 160 / Math.max(bitmap.width, bitmap.height));
    const canvas = new OffscreenCanvas(Math.max(1, Math.round(bitmap.width * scale)), Math.max(1, Math.round(bitmap.height * scale)));
    canvas.getContext("2d")!.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    bytes = new Uint8Array(await (await canvas.convertToBlob({ type: "image/jpeg", quality: 0.8 })).arrayBuffer());
  } catch {
    bytes = null;
  }
  if (thumbs.size >= 100) {
    const oldest = thumbs.keys().next().value;
    if (oldest) thumbs.delete(oldest);
  }
  thumbs.set(url, bytes);
  return bytes ?? undefined;
}

/** The last message only, without anything that points at this page's object URLs. */
function previewMessage(message: Conversation["messages"][number], chatId: string) {
  const { upload: _upload, sticker, media, linkPreview: _link, reactions: _reactions, callTranscript: _transcript, callSummary: _summary, messageSummary: _messageSummary, ...rest } = message;
  return {
    ...rest,
    ...(sticker ? { sticker: { ...sticker, src: sticker.pack === "own" ? "" : sticker.src } } : {}),
    // A voice message keeps its transcript (the sender's, else this account's saved fallback), so
    // the cached row shows it at once (docs/specs/voice-transcription.md "Previews").
    ...(media?.length ? { media: media.map(({ kind, width, height, duration, filename, transcript }, index) => {
      const text = kind === "audio" ? transcript ?? savedVoiceTranscript(chatId, message.id, index) : null;
      return { kind, width, height, ...(duration ? { duration } : {}), ...(filename ? { filename } : {}), ...(text?.text ? { transcript: { text: text.text, ...(text.lang ? { lang: text.lang } : {}) } } : {}) };
    }) } : {}),
  };
}

/** What a saved list looks like (cheap): saving waits until it changed. */
function listSignature() {
  return JSON.stringify([
    cacheAccount(),
    demo.conversations.filter((chat) => !chat.request).map((chat) => {
      const last = lastPreviewMessage(chat.messages, false);
      return [chat.id, chat.title, chat.personIds, chat.unread, chat.pinned, chat.archived, chat.mutedUntil, chat.reminder,
        chat.waitingSince, chat.lastActivityAt, chat.listSequence, chat.deviceReadThrough, chat.group?.name, chat.group?.photo, last?.id, last?.text, last?.deleted,
        last?.attachment, last?.media?.map((m, index) => [m.kind, m.filename, m.duration,
          m.transcript?.text ?? (m.kind === "audio" ? savedVoiceTranscript(chat.id, last.id, index)?.text : undefined)])];
    }),
    demo.people.filter((p) => p.id.startsWith(AUTHOR_PREFIX)).map((p) => [p.id, p.name, p.avatar]),
  ]);
}
async function snapshotChatList(account: string) {
  const chats: CachedChat[] = [];
  const partners = new Set<string>();
  for (const chat of demo.conversations) {
    if (chat.request) continue;
    // Receipts are never cached (docs/specs/chat-receipts.md); neither is a message still on its way.
    const { group, messages, receipts: _receipts, ...rest } = chat;
    const last = lastPreviewMessage(messages, false);
    let cachedGroup: CachedChat["group"];
    if (group) {
      const { photo, joinRequests: _requests, inviteLink: _link, ...meta } = group;
      const bytes = await thumbnail(photo);
      cachedGroup = { ...meta, ...(bytes ? { photo: bytes, photoVersion: groupPhotos.get(chat.id)?.version ?? 0 } : {}) };
    }
    for (const id of chat.personIds) partners.add(id);
    chats.push({ ...rest, ...(cachedGroup ? { group: cachedGroup } : {}), messages: last ? [previewMessage(last, chat.id)] : [] });
  }
  const people: CachedPerson[] = [];
  for (const person of demo.people) {
    if (!partners.has(person.id)) continue;
    const direct = demo.conversations.some((chat) => !chat.group && chat.personIds[0] === person.id);
    const picture = direct ? await thumbnail(person.avatar) : undefined;
    people.push({ id: person.id, name: person.name, handle: person.handle, ...(picture ? { picture, pictureAi: !!person.avatarAi, picturePublic: peerImages.get(person.id.slice(AUTHOR_PREFIX.length))?.kind === "public" } : {}) });
  }
  return { account, chats, people };
}

/** After a sync (and every later change), the list is sealed again, about a second later. */
let saverStop: (() => void) | null = null;
function startChatListSaver() {
  saverStop?.();
  let saved = "";
  let timer: ReturnType<typeof setTimeout> | undefined;
  let saving = false;
  const save = async () => {
    timer = undefined;
    const account = cacheAccount();
    // Only lists the server confirmed, and never while another tab owns the device.
    if (!account || !chatListStatus.synced || chatListStatus.fromCache || saving || !holdsLock) return;
    const signature = listSignature();
    if (signature === saved) return;
    saving = true;
    try {
      await saveChatList(await snapshotChatList(account));
      saved = signature;
    } catch {
      /* Storage blocked or full: the list just loads from the server next time. */
    } finally {
      saving = false;
      // A change while sealing (or one skipped because of it): save again.
      if (!timer && listSignature() !== saved) timer = setTimeout(() => void save(), 1000);
    }
  };
  const unsubscribe = subscribeStore(() => {
    if (!timer) timer = setTimeout(() => void save(), 1000);
  });
  saverStop = () => {
    unsubscribe();
    if (timer) clearTimeout(timer);
  };
}

// ---- one tab at a time ("Use here") ----------------------------------------------------------

/** The "Use here" question shown when a step needs the device another live tab has open. */
export const deviceLock = observable({ asking: false, busy: false });
let answer: ((useHere: boolean) => void) | null = null;
export function answerUseHere(useHere: boolean) {
  deviceLock.asking = false;
  answer?.(useHere);
  answer = null;
}

/**
 * Liveness: while this tab's worker holds the device lock, this page answers other tabs' pings.
 * A page that is frozen (or gone) can't answer, so its lock counts as stale and is taken over.
 */
let holdsLock = false;
if (typeof BroadcastChannel !== "undefined") {
  const liveness = new BroadcastChannel("socialhub-device");
  liveness.onmessage = (event: MessageEvent<{ type: string }>) => {
    if (event.data?.type === "ping" && holdsLock) liveness.postMessage({ type: "pong", from: "page" });
  };
}

/** The worker handed the device to another tab: stop background work and go passive. */
function becomePassive() {
  closePageReader();
  holdsLock = false;
  saverStop?.();
  forgetProfileImages();
  stopSyncLoop();
  stopSocial();
  void import("../calls/real").then(({ stopRealCalls }) => stopRealCalls());
  ++feedRevision;
  rememberOwnKey(null);
  session.status = null;
  session.phase = "passive";
}

/** Take the device from the other tab and open it here, without a reload. */
async function takeOver() {
  deviceLock.busy = true;
  try {
    const started = await core<Started>("take_over");
    resetStores();
    chatListStatus.synced = false;
    startChatListSaver();
    session.phase = "starting";
    adoptStarted(started);
  } finally {
    deviceLock.busy = false;
  }
}

/** "Use here" on the passive full-screen state. */
export async function useHere() {
  try {
    await takeOver();
  } catch (error) {
    session.phase = "passive";
    notify(String((error as Error).message ?? error));
  }
}

/**
 * Before a step that opens or writes the encrypted device state: make this tab the owner. A
 * free or stale lock is taken silently; a live other tab makes the user choose "Use here".
 * Resolves `true` when opening the device here signed in to an existing account (the step that
 * asked, such as a login form, is then moot). Rejects `locked_elsewhere` when the user declines.
 * `here`: they came to this tab just now, by scanning a code (a phone's camera opens a new tab each
 * time): take the device over without asking.
 */
export async function claimDevice(here = false): Promise<boolean> {
  await startRealBackend();
  if (session.phase !== "elsewhere" && session.phase !== "passive") return false;
  const started = await core<Started>("start");
  if (started.locked_elsewhere) {
    const useHere = here || await new Promise<boolean>((resolve) => {
      answer?.(false);
      answer = resolve;
      deviceLock.asking = true;
    });
    if (!useHere) throw new Error("locked_elsewhere");
    await takeOver();
  } else {
    resetStores();
    adoptStarted(started);
  }
  return (session.phase as string) === "signed_in";
}
