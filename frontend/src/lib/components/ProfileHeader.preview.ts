import { sampleContact } from './contact-fixtures';
import {people,me} from '#lib/fixtures';
const callbacks={onFollow:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'follow'})),onMessage:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'message'})),onMeet:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'meet'})),onEdit:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'edit'}))};
export default {person:structuredClone(people[3]),...callbacks};
export const variants={connected:{person:structuredClone(people[0]),...callbacks},own:{person:structuredClone(me),own:true,...callbacks},pending:{person:structuredClone(people[3]),pending:true,...callbacks},closeFriend:{person:{...structuredClone(people[0]),closeFriend:true},...callbacks},contact:{contact:structuredClone(sampleContact),...callbacks},contactCloseFriend:{contact:{...structuredClone(sampleContact),closeFriend:true},...callbacks}};

export const layout='fill';
