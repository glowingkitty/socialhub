import type {Person,Post} from './types';

export interface CircleContext {city:string;country:string;}
export interface PeopleCircle {id:string;tier:number;title:string;city?:string;country?:string;distanceKm?:number;people:Person[];}
export interface PostCircle extends PeopleCircle {posts:Post[];}
export type CircleFilter='all'|'close'|'met'|'following'|'discover';
export type PostAudienceFilter='all'|'public'|'met'|'close';

// Illustrative distances from the seeded Berlin context, not live location data.
const berlinDistances:Record<string,number>={Potsdam:35,Leipzig:150,Dresden:165,Hamburg:255,Hannover:250};
const normalize=(value:string|undefined|null)=>value?.trim().toLocaleLowerCase('en')??'';
export function circleContext(me:Person):CircleContext {return {city:me.currentCity?.trim()||'Berlin',country:me.country?.trim()||'Germany'};}

let visitSeed:string|undefined;
export function circleVisitSeed():string {
 if(visitSeed)return visitSeed;
 const key='socialhub-circle-order-v1';
 try{const saved=typeof sessionStorage!=='undefined'?sessionStorage.getItem(key):null;if(saved){visitSeed=saved;return saved;}}catch{/* Storage can be unavailable in a private browsing context. */}
 visitSeed=typeof crypto!=='undefined'&&typeof crypto.randomUUID==='function'?crypto.randomUUID():String(Math.random());
 try{if(typeof sessionStorage!=='undefined')sessionStorage.setItem(key,visitSeed);}catch{/* Keep this visit's in-memory seed. */}
 return visitSeed;
}
function rank(id:string,seed:string):number {let result=2166136261;for(const char of `${seed}:${id}`){result^=char.charCodeAt(0);result=Math.imul(result,16777619);}return result>>>0;}
export function orderPeople(people:Person[],seed=circleVisitSeed()):Person[]{return [...people].sort((a,b)=>rank(a.id,seed)-rank(b.id,seed)||a.id.localeCompare(b.id));}

function placement(person:Person,context:CircleContext):Omit<PeopleCircle,'people'>|null {
 const city=person.currentCity?.trim();
 if(person.connected&&city){
  const local=normalize(city)===normalize(context.city);
  return {id:`current:${normalize(city)}`,tier:local?1:2,city,title:city,
   distanceKm:local?0:normalize(context.city)==='berlin'?berlinDistances[city]:undefined};
 }
 if(person.connected)return {id:'met:unknown',tier:3,title:'Location not shared'};
 if(person.following)return {id:'following',tier:4,title:'Following'};
 return null;
}
export function ordered<T extends PeopleCircle>(groups:T[]):T[]{return groups.sort((a,b)=>a.tier-b.tier||(a.tier===2?(a.distanceKm??Infinity)-(b.distanceKm??Infinity):0)||(a.city??a.country??'').localeCompare(b.city??b.country??''));}
/** Shared current cities first; followed-only profiles never imply current presence. */
export function peopleCircles(people:Person[],context:CircleContext,seed=circleVisitSeed()):PeopleCircle[]{
 const groups=new Map<string,PeopleCircle>();const seen=new Set<string>();
 for(const person of people){if(person.id==='me'||seen.has(person.id))continue;seen.add(person.id);const where=placement(person,context);if(!where)continue;
  let group=groups.get(where.id);if(!group){group={...where,people:[]};groups.set(where.id,group);}group.people.push(person);
 }
 return ordered([...groups.values()]).map(group=>({...group,people:orderPeople(group.people,seed)}));
}
export function relationMatches(person:Person,filter:CircleFilter):boolean {
 return filter==='all'||filter==='discover'||filter==='close'&&person.connected&&person.closeFriend===true||filter==='met'&&person.connected||filter==='following'&&person.following;
}
export function canViewPost(post: Post, author: Person, viewerId: string): boolean {
 return post.audience === 'public' || post.authorId === viewerId ||
  (author.connected && (post.audience === 'met' || author.closeFriend === true));
}
/** Keep original post ordering within each circle and check actual met consent. */
export function postCircles(posts:Post[],people:Person[],me:Person,context:CircleContext,filter:CircleFilter='all',audience:PostAudienceFilter='all',search=''):PostCircle[]{
 const authors=new Map(people.map(person=>[person.id,person]));authors.set(me.id,me);
 const groups=new Map<string,PostCircle>();const seen=new Set<string>();const query=search.trim().toLocaleLowerCase('en');
 for(const post of posts){if(seen.has(post.id))continue;seen.add(post.id);const author=authors.get(post.authorId);if(!author)continue;
  const own=post.authorId===me.id;
  if(!canViewPost(post,author,me.id))continue;
  if(filter==='discover'&&post.audience!=='public')continue;
  if(!own&&!relationMatches(author,filter))continue;
  if(audience!=='all'&&post.audience!==audience)continue;
  if(query&&!`${post.text} ${author.name}`.toLocaleLowerCase('en').includes(query))continue;
  let where=own?{id:`current:${normalize(context.city)}`,tier:1,city:context.city,title:context.city,distanceKm:0}:placement(author,context);
  if(filter==='discover'&&!own){if(post.audience!=='public')continue;where={id:'discover',tier:8,title:'Public posts to discover'};}
  if(!where)continue;
  let group=groups.get(where.id);if(!group){group={...where,people:[],posts:[]};groups.set(where.id,group);}group.posts.push(post);if(!group.people.some(person=>person.id===author.id))group.people.push(author);
 }
 return ordered([...groups.values()]);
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
