import { REAL_BACKEND } from "./backend/mode";
import { matchesPost } from "./search-text";
import type {Person,Post} from './types';
import {isDemoFiller} from './demo-filler';

export interface CircleContext {city:string;country:string;}
export type CircleFilter='all'|'connections'|'close'|'met'|'following'|'discover';
export type PostAudienceFilter='all'|'public'|'met'|'close';

/** Your city: where you are now, else your public city (accounts), else Berlin. */
export function circleContext(me:Person):CircleContext {return {city:me.currentCity?.trim()||me.homeCity?.split(',')[0].trim()||'Berlin',country:me.country?.trim()||'Germany'};}

let visitSeed:string|undefined;
export function circleVisitSeed():string {
 if(visitSeed)return visitSeed;
 const key='socialhub-circle-order-v1';
 try{const saved=typeof sessionStorage!=='undefined'?sessionStorage.getItem(key):null;if(saved){visitSeed=saved;return saved;}}catch{/* Storage can be unavailable in a private browsing context. */}
 visitSeed=typeof crypto!=='undefined'&&typeof crypto.randomUUID==='function'?crypto.randomUUID():String(Math.random());
 try{if(typeof sessionStorage!=='undefined')sessionStorage.setItem(key,visitSeed);}catch{/* Keep this visit's in-memory seed. */}
 return visitSeed;
}
export function rank(id:string,seed:string):number {let result=2166136261;for(const char of `${seed}:${id}`){result^=char.charCodeAt(0);result=Math.imul(result,16777619);}return result>>>0;}
export function orderPeople(people:Person[],seed=circleVisitSeed()):Person[]{return [...people].sort((a,b)=>rank(a.id,seed)-rank(b.id,seed)||a.id.localeCompare(b.id));}

export function relationMatches(person:Person,filter:CircleFilter):boolean {
 return filter==='all'||filter==='discover'||filter==='close'&&!isDemoFiller(person)&&person.connected&&person.closeFriend===true||(filter==='met'||filter==='connections')&&!isDemoFiller(person)&&person.connected||filter==='following'&&person.following;
}
export function canViewPost(post: Post, author: Person, viewerId: string): boolean {
 // Real backend: a post is only here if the server delivered it and this device could decrypt
 // it, which already decided who may read it (close friends are the author's private list).
 if (REAL_BACKEND) return true;
 return post.audience === 'public' || post.authorId === viewerId ||
  (author.connected && (post.audience === 'met' || author.closeFriend === true));
}
/**
 * The posts a filter shows, in their original order (grouping is `circle-order.ts`). Checks
 * actual met consent: non-public posts only from connections (filler never counts).
 */
export function visiblePosts(posts:Post[],people:Person[],me:Person,filter:CircleFilter='all',audience:PostAudienceFilter='all',search=''):Post[]{
 const authors=new Map(people.map(person=>[person.id,person]));authors.set(me.id,me);
 const seen=new Set<string>();
 return posts.filter(post=>{
  if(seen.has(post.id))return false;seen.add(post.id);
  const author=authors.get(post.authorId);if(!author)return false;
  const own=post.authorId===me.id;
  if(!own&&isDemoFiller(author)&&post.audience!=='public')return false;
  if(!canViewPost(post,author,me.id))return false;
  if(filter==='discover'&&post.audience!=='public')return false;
  if(!own&&!relationMatches(author,filter))return false;
  if(audience!=='all'&&post.audience!==audience)return false;
  return matchesPost(search,post,author.name);
 });
}

/** Add only the new metadata fields; saved content and relationships always win. */
export function fillCircleMetadata(person:Person,seed:Person|undefined):boolean {
 let changed=false;const sameLegacyLocation=!!seed&&person.location===seed.location;
 const defaults={homeCity:(sameLegacyLocation?seed?.homeCity:undefined)||person.location||'',country:sameLegacyLocation?seed?.country:undefined,currentCity:sameLegacyLocation?seed?.currentCity:null,closeFriend:seed?.closeFriend??false};
 for(const key of ['homeCity','country','currentCity','closeFriend'] as const){
  if(!Object.prototype.hasOwnProperty.call(person,key)&&defaults[key]!==undefined){Object.assign(person,{[key]:defaults[key]});changed=true;}
 }
 return changed;
}
