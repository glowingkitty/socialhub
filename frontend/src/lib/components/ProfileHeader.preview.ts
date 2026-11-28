import { sampleContact } from './contact-fixtures';
import {people,me} from '#lib/fixtures';
const fire=(detail:string)=>()=>document.dispatchEvent(new CustomEvent('preview-action',{detail}));
const callbacks={onFollow:fire('follow'),onMessage:fire('message'),onMeet:fire('meet'),onWithdraw:fire('withdraw'),onRelation:(relation:string)=>document.dispatchEvent(new CustomEvent('preview-action',{detail:`relation:${relation}`})),onRemoveConnection:fire('remove'),onInvite:fire('invite'),onEdit:fire('edit')};
export default {person:structuredClone(people[3]),...callbacks};
export const variants={connected:{person:structuredClone(people[0]),...callbacks},own:{person:structuredClone(me),own:true,...callbacks},ownVerified:{person:{...structuredClone(me),verified:{at:Date.UTC(2026,10,28),expires:Date.UTC(2099,10,28)}},own:true,...callbacks},connectedVerified:{person:{...structuredClone(people[0]),verified:{at:Date.UTC(2026,10,28),expires:Date.UTC(2099,10,28)}},...callbacks},ownAi:{person:{...structuredClone(me),avatarAi:true},own:true,...callbacks},connectedAi:{person:{...structuredClone(people[0]),avatarAi:true},...callbacks},pending:{person:structuredClone(people[3]),pending:true,...callbacks},closeFriend:{person:{...structuredClone(people[0]),closeFriend:true},...callbacks},contact:{contact:structuredClone(sampleContact),...callbacks},contactCloseFriend:{contact:{...structuredClone(sampleContact),closeFriend:true},...callbacks}};

export const layout='fill';
