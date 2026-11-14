export interface Person { id: string; name: string; handle: string; location: string; tagline: string; about: string; avatar: string; cover: string; connected: boolean; following: boolean; mutual: number; interests: string[]; currentCity?:string|null; homeCity?:string; country?:string; closeFriend?:boolean; privateName?: string; contacts?: {phone?:string;signal?:string;instagram?:string;email?:string;bluesky?:string}; }
export interface Comment { id: string; author: string; text: string; }
export interface Post { id: string; authorId: string; text: string; time: string; audience: 'met' | 'public'; image?: string; imageAlt?: string; video?:string; mediaLayout?:'landscape'|'portrait'; ai?: boolean; liked: boolean; likes: number; comments: Comment[]; }
export interface EventItem { id: string; title: string; venue: string; spaceId: string; date: string; time: string; image: string; description: string; category: string; attendees: string[]; going: boolean; address: string; x: number; y: number; }
export interface SpaceItem { id: string; title: string; distance: string; rating: string; image: string; description: string; category: string; visitors: string[]; saved: boolean; address: string; hours: string; x: number; y: number; }
export interface Message { id: string; authorId: string; text: string; time: string; }
export interface Conversation { id: string; personIds: string[]; title: string; unread: number; messages: Message[]; }
export type Section = 'people' | 'posts' | 'events' | 'spaces' | 'chats' | 'add_contact' | 'profile';

export interface SharePreset {id:string;name:string;displayName:string;channels:string[];color:string;}
export interface Project {id:string;title:string;description:string;image:string;memberIds:string[];spaceId:string;}
