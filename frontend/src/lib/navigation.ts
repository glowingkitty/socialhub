import { shortPostId } from "./post-share-route";
import { ownPostTarget } from "./own-post-route";
import type {Section} from './types';
import { HOME } from './home/switch';

export const sections:readonly Section[]=['home','people','posts','events','spaces','chats','add_contact','profile'];
const isSection=(value:string):value is Section=>sections.includes(value as Section);
/** Where the app starts. */
export const startSection:Section=HOME?'home':'people';
/** Product fragments select a section; unknown fragments safely show the start. */
export const testFlightInvite = "https://testflight.apple.com/join/fhNxjpA7";

export function currentSection(hash:string):Section {
 let value=hash.replace(/^#/,'');
 try{value=decodeURIComponent(value);}catch{return startSection;}
 if(value==='communities')return 'spaces';
 return isSection(value)&&(HOME||value!=='home')?value:startSection;
}
export function sectionFromPath(path:string):Section|null {
 const value=path.replace(/^\/+|\/+$/g,'');
 if(value==='communities')return 'spaces';
 return isSection(value)&&(HOME||value!=='home')?value:null;
}
/** Resolve both legacy paths and modern hash routes, including direct links to a post. */
export function sectionForUrl(url: URL): Section {
  const postHash = ownPostTarget(url) || shortPostId(url.pathname) ? "#posts" : "";
  return sectionFromPath(url.pathname) ?? currentSection(url.hash || postHash);
}

interface SectionLinkOptions {
 url?:URL|string|{readonly href:string};
 palette?:string;
 query?:Record<string,string|null|undefined>;
 preservePanel?:boolean;
}
/** Keep global preferences and the persistent detail pane on the one app URL. */
export function sectionHref(section:Section,options:SectionLinkOptions={}):string {
 const base=typeof window==='undefined'?'http://localhost/':window.location.href;
 const requested=options.url;
 const source=new URL(typeof requested==='string'?requested:requested?.href??base,base);
 const query=new URLSearchParams(source.search);
 // Preview controls configure the development canvas, never the product app.
 for(const key of ['chrome','width','height','background','embedded','variant','props'])query.delete(key);
 const ownPostPath=/^\/profile\/own\/posts\//.test(source.pathname);
 if(options.preservePanel===false){query.delete('panel');query.delete('person');query.delete('from');if(ownPostPath)query.delete('comments');}
 if(options.palette)query.set('palette',options.palette);
 for(const [key,value]of Object.entries(options.query??{})){
  if(value==null)query.delete(key);else query.set(key,value);
 }
 const search=query.toString();
 return `${ownPostPath&&options.preservePanel!==false?source.pathname:'/'}${search?`?${search}`:''}#${section==='spaces'?'communities':section}`;
}
