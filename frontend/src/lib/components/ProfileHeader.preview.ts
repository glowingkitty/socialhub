import { sampleContact } from './contact-fixtures';
import {people,me} from '#lib/fixtures';
import {LOADING_AVATAR,loadingBackground} from '#lib/private-media-loading';
const fire=(detail:string)=>()=>document.dispatchEvent(new CustomEvent('preview-action',{detail}));
const callbacks={onFollow:fire('follow'),onMessage:fire('message'),onMeet:fire('meet'),onWithdraw:fire('withdraw'),onRelation:(relation:string)=>document.dispatchEvent(new CustomEvent('preview-action',{detail:`relation:${relation}`})),onRemoveConnection:fire('remove'),onInvite:fire('invite'),onEdit:fire('edit')};
export default {person:structuredClone(people[3]),...callbacks};
export const variants={connected:{person:structuredClone(people[0]),...callbacks},own:{person:structuredClone(me),own:true,...callbacks},ownVerified:{person:{...structuredClone(me),verified:{at:Date.UTC(2026,10,28),expires:Date.UTC(2099,10,28)}},own:true,...callbacks},connectedVerified:{person:{...structuredClone(people[0]),verified:{at:Date.UTC(2026,10,28),expires:Date.UTC(2099,10,28)}},...callbacks},ownAi:{person:{...structuredClone(me),avatarAi:true},own:true,...callbacks},connectedAi:{person:{...structuredClone(people[0]),avatarAi:true},...callbacks},backgroundAi:{person:{...structuredClone(people[0]),background:{card:people[0].cover,header:people[0].cover,crop:{header:{x:0.5,y:0.5,zoom:1},card:{x:0.5,y:0.5,zoom:1}},ai:true}},...callbacks},bothAi:{person:{...structuredClone(people[0]),avatarAi:true,background:{card:people[0].cover,header:people[0].cover,crop:{header:{x:0.5,y:0.5,zoom:1},card:{x:0.5,y:0.5,zoom:1}},ai:true}},...callbacks},pending:{person:structuredClone(people[3]),pending:true,...callbacks},closeFriend:{person:{...structuredClone(people[0]),closeFriend:true},...callbacks},contact:{contact:structuredClone(sampleContact),...callbacks},contactCloseFriend:{contact:{...structuredClone(sampleContact),closeFriend:true},...callbacks},
  connectedActions:{person:{...structuredClone(people[0]),closeFriend:false},...callbacks,onCall:fire('call'),onShare:fire('share')},
  // A private picture and background still on their way (docs/specs/profile-images.md "Own devices"): loading, never the public ones.
  ownPrivateLoading:{person:{...structuredClone(me),avatar:LOADING_AVATAR,background:loadingBackground()},own:true,...callbacks},
  connectedPrivateLoading:{person:{...structuredClone(people[0]),avatar:LOADING_AVATAR,background:loadingBackground()},...callbacks}};

export const layout='fill';
