export interface Person { id: string; name: string; handle: string; location: string; tagline: string; about: string; avatar: string; cover: string; connected: boolean; following: boolean; mutual: number; interests: string[]; currentCity?:string|null; homeCity?:string; country?:string; closeFriend?:boolean; privateName?: string; contacts?: {phone?:string;signal?:string;instagram?:string;email?:string;bluesky?:string}; /** Optional profile home address, shared with close friends only (never with everyone they've met). */ homeAddress?: HomeAddress; /** Where you met (connected people only). */ meetingPlace?: MeetingPlace; /** "Currently visiting <city>" (opt-in, city level, with an end time). */ visiting?: Visit; }
export interface Comment { id: string; author: string; text: string; }
/**
 * Where a post was shared from, at the precision the author chose. City/country store the
 * place's centre, never the author's real position; only "exact" stores a spot. In the
 * real backend this sits inside the end-to-end encrypted post payload (post audience only).
 */
export interface PostLocation { precision: 'city' | 'country' | 'exact'; label: string; latitude: number; longitude: number; }
export interface Post { id: string; authorId: string; text: string; time: string; audience: 'met' | 'public'; image?: string; imageAlt?: string; video?:string; mediaLayout?:'landscape'|'portrait'; ai?: boolean; liked: boolean; likes: number; comments: Comment[]; location?: PostLocation; }
export interface EventItem { id: string; title: string; venue: string; spaceId: string; date: string; time: string; image: string; description: string; category: string; attendees: string[]; going: boolean; address: string; x: number; y: number; latitude?: number; longitude?: number; }
export interface SpaceItem { id: string; title: string; distance: string; rating: string; image: string; description: string; category: string; visitors: string[]; saved: boolean; address: string; hours: string; x: number; y: number; latitude?: number; longitude?: number; }
/** A sticker from the local demo packs, sent as its own message (no bubble). */
export interface MessageSticker { id: string; pack: string; src: string; alt: string; }
export interface Message { id: string; authorId: string; text: string; time: string; sticker?: MessageSticker; }
export interface Conversation { id: string; personIds: string[]; title: string; unread: number; messages: Message[]; }
export type Section = 'people' | 'posts' | 'events' | 'spaces' | 'chats' | 'add_contact' | 'profile';

export interface SharePreset {id:string;name:string;displayName:string;channels:string[];color:string;}
export interface Project {id:string;title:string;description:string;image:string;memberIds:string[];spaceId:string;}

export type ContactPlatform = 'instagram' | 'whatsapp' | 'signal' | 'telegram' | 'link' | 'text';
export type AccountSource = 'camera' | 'photo' | 'paste' | 'typed';
/** One scanned/pasted account. `raw` is exactly what was scanned; the rest is derived for display. */
export interface LinkedAccount { id: string; platform: ContactPlatform; kind: string; raw: string; href: string | null; label: string; handle?: string; phone?: string; note?: string; addedAt: string; via: AccountSource; }
export interface ContactLocation { latitude: number; longitude: number; accuracy: number; }
/** Where two people met: a nearby OSM place, a searched place, typed text or just coordinates. */
export interface MeetingPlace { name: string; address?: string; city?: string; country?: string; latitude?: number; longitude?: number; source: 'nearby' | 'search' | 'typed' | 'here'; }
export interface GeoPoint { latitude: number; longitude: number; }
/**
 * Who sees that someone is visiting a city: close friends only, everyone they've met
 * (the default) or nobody. Never plain followers. Home addresses stay close-friends only.
 */
export type VisitAudience = 'close-friends' | 'met' | 'nobody';
/**
 * "Currently visiting <city>": opt-in, city level only (the city's centre, never a real
 * position), with an end time; paused hides it at once. In the real backend this is
 * end-to-end encrypted to the chosen audience.
 */
export interface Visit { city: string; country?: string; latitude: number; longitude: number; /** ISO end time. */ until: string; audience: VisitAudience; paused?: boolean; }
/** Home address picked from street-level search (Photon) or typed. Sensitive: kept in browser storage only, never in URLs or logs. */
export interface HomeAddress { label: string; street?: string; housenumber?: string; postcode?: string; city?: string; country?: string; latitude?: number; longitude?: number; source: 'search' | 'typed'; }
/** Browser-local contact. Older entries may only carry name/email/phone/notes (manual form) or context/location (first quick-add prototype). */
export interface SavedContact { id: string; name: string; email: string; phone: string; notes: string; accounts?: LinkedAccount[]; addedAt?: string; updatedAt?: string; photoId?: string; homeCities?: string[]; meetingPlace?: MeetingPlace | null; homeAddress?: HomeAddress | null; homeCityPoints?: Record<string, GeoPoint>; context?: string; location?: ContactLocation | null; /** Highlighted as a close friend (ring + star badge) in the profile, grid and map. */ closeFriend?: boolean; }
