import {demo} from '#lib/demo';
const callbacks={person:demo.people.find(person=>person.id==='marco')??demo.people[0],onBack:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'back'})),onMessage:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'message'}))};
export default callbacks;
export const variants={standard:callbacks};
export const layout='fill';
