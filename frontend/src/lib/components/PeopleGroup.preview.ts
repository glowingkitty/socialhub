import {people} from '#lib/fixtures';
export default {title:'People you have met, from Hamburg',eyebrow:'For your upcoming visit:',people:[people[6],people[0],people[1],people[2]],onOpen:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'profile'}))};
export const variants={nearby:{title:'People nearby in Berlin',eyebrow:'',people:people.slice(0,4)},country:{title:'People in Germany',eyebrow:'',people:people.slice(4,8)}};
