import {events,spaces} from '#lib/fixtures';
const onSelect=(id:string)=>window.dispatchEvent(new CustomEvent('preview-map-select',{detail:id}));
export default {kind:'event' as const,items:events,onSelect};
export const variants={compact:{kind:'event' as const,items:events,onSelect},spaces:{kind:'space' as const,items:spaces,onSelect},selected:{kind:'event' as const,items:events,selectedId:'crafting',onSelect},empty:{kind:'event' as const,items:[],onSelect}};
