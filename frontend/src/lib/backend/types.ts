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
import type { PostLocation, SavedContact } from "../types";

export type BackendMode = "fixtures" | "real";

/** `status` from the core: who is signed in on this device. */
export interface CoreStatus {
  signed_in: boolean;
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
  location?: { precision: "city" | "country" | "exact"; label: string; lat_e6: number; lon_e6: number } | null;
  likes?: { count: number; liked: boolean };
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
export interface PostsBackend {
  publish(post: { text: string; audience: "met" | "public"; location?: PostLocation }): Promise<void>;
}
export interface Backend {
  mode: BackendMode;
  contacts: ContactsBackend;
  posts: PostsBackend;
  /** Toast wording: "in this browser" / "from this browser" (fixtures), "to/from your account" (real). */
  savedWhere: string;
  deletedWhere: string;
}
