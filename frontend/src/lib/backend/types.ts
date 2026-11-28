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
import type { Comment, Post, PostLocation, PostStatus, SavedContact } from "../types";
import type { PreparedPostMedia } from "../demo-post-media";

export type BackendMode = "fixtures" | "real";

/** The private profile's shared fields (core `profile_shared_set`, docs/specs/private-profile.md). */
export interface SharedProfile {
  name?: string | null;
  username?: string | null;
  photo?: string | { mime: string; data: string } | null;
  accounts?: CoreAccount[];
  phone?: string | null;
  email?: string | null;
  home_city?: CorePlace | null;
  home_address?: CorePlace | null;
  note?: string | null;
}

/** `status` from the core: who is signed in on this device. */
export interface CoreStatus {
  signed_in: boolean;
  anonymous?: boolean;
  guest_online?: boolean;
  account: { id: string; username: string } | null;
  email: string | null;
  device_id: string;
}

/** A place in the core's display shape (decimal coordinates). */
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
  id: string;
  name: string;
  phone: string | null;
  email: string | null;
  notes: string | null;
  relationship: "met" | "close_friend";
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
  relationship?: "met" | "close_friend";
  home_cities: CorePlace[];
  home_address: CorePlace | null;
  met: CorePlace | null;
  accounts: CoreAccount[];
}
export interface CorePost {
  id: string;
  author: string;
  author_id: string;
  created_at: string;
  text?: string;
  visibility?: "public" | "private";
  body_access?: string;
  audience_kind?: "met" | "close";
  location?: { precision: "city" | "country" | "exact"; label: string; lat_e6: number; lon_e6: number } | null;
  likes?: number;
  liked?: boolean;
  /** Media descriptors (the manifests with keys stay in the core). */
  media?: { index: number; mime: string; size: number; preview: boolean }[] | null;
  /** Own posts only: the server's state and the moderation reason of a public post. */
  status?: string | null;
  moderation?: { outcome?: string; category?: string; reason?: string } | null;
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
  /** Create (no id) or update a contact. `draft.photo` is a new image to store. */
  save(draft: ContactDraft, id?: string): Promise<SavedContact>;
  remove(id: string): Promise<void>;
}
/** Posts: publishing from the composer (the feed itself is read from `demo.posts`). */
export type PublishAudience = "public" | "met" | "close";

export interface CorePerson {
  id: string;
  username: string;
  /** Username received end-to-end encrypted from this person (peer card), if any. */
  card_name?: string | null;
}
export interface CoreConnection {
  peer: CorePerson;
  close: boolean;
}
export interface ChatBackend {
  refresh(): Promise<void>;
  create(personId: string): Promise<string>;
  read(id: string): Promise<void>;
  send(id: string, text: string, file?: File): Promise<void>;
  download(chatId: string, messageId: string, name: string): Promise<void>;
}
/** What a person can report and why (matches the server's reasons). */
export type ReportReason = "harassment" | "hate" | "threat" | "violence" | "sexual" | "child_safety" | "self_harm" | "disinformation" | "toxic" | "spam" | "other";
export interface ReportTarget { kind: "post" | "profile" | "message"; id: string; reason: ReportReason; note?: string; text?: string; chatId?: string }
export interface PostsBackend {
  refresh?: () => Promise<void>;
  publish(post: { text: string; audience: PublishAudience; location?: PostLocation; media?: PreparedPostMedia[] }): Promise<{ id: string; status?: PostStatus; reason?: string } | string | undefined>;
  /** Delete one's own post. */
  remove?: (post: Post) => Promise<void>;
  /** Report a post, profile or chat message; a reported post is hidden for the reporter. */
  report?: (target: ReportTarget) => Promise<{ restricted: boolean }>;
  /** One person's posts as this account may see them (profile Posts tab). */
  authorPosts?: (personId: string) => Promise<Post[]>;
  hasOlder?: () => boolean;
  loadOlder?: () => Promise<void>;
  like?: (post: Post) => Promise<void>;
  replies?: (post: Post) => Promise<Comment[]>;
  reply?: (post: Post, text: string) => Promise<void>;
}
export interface Backend {
  mode: BackendMode;
  contacts: ContactsBackend;
  posts: PostsBackend;
  chats?: ChatBackend;
  connectionCodes?: {
    create(): Promise<{ token: string; refresh_in_ms: number; profile_key?: string | null }>;
    scan(token: string): Promise<{ id: string; name: string; pending: boolean }>;
    requests(): Promise<{ id: string; name: string }[]>;
    accept(id: string): Promise<void>;
    decline(id: string): Promise<void>;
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
  };
  /** Guests: open the username and consent sheet if needed, then create the device identity. */
  ensureIdentity?: (reason: import("../local-profile").ProfileReason) => Promise<void>;
  /** Guests: rename the local profile; connections get the new name end-to-end encrypted. */
  renameProfile?: (username: string) => Promise<void>;
  /** Files in chats are for accounts only. */
  canAttachFiles?: () => boolean;
  /** Global availability of a username for signup, with free alternatives. */
  checkUsername?: (name: string) => Promise<{ valid: boolean; available: boolean; suggestions: string[] }>;
  events?: {
    refresh(): Promise<void>;
    create(event: { title: string; description: string; starts_at: string; ends_at: string; external_url?: string }): Promise<void>;
    join(id: string): Promise<void>;
  };
  spaces?: {
    refresh(): Promise<void>;
    create(space: { title: string; address: string; city: string; category: string; description: string; hours: string }): Promise<void>;
    save(id: string, saved: boolean): Promise<void>;
  };
  canSearchPeople?: () => boolean;
  searchPeople?: (query: string) => Promise<import("../types").Person[]>;
  follow?: (id: string, following: boolean) => Promise<void>;
  disconnect?: (id: string) => Promise<void>;
  requestConnection?: (id: string) => Promise<void>;
  refreshPeople?: () => Promise<void>;
  setClose?: (id: string, close: boolean) => Promise<void>;
  /** Toast wording: "in this browser" / "from this browser" (fixtures), "to/from your account" (real). */
  savedWhere: string;
  deletedWhere: string;
}
