import {events,spaces} from '#lib/fixtures';
const onOpen=()=>window.dispatchEvent(new CustomEvent('preview-open'));
export default {kind:'event' as const,item:events[0],onOpen};
export const variants={watchEvent:{kind:'event' as const,item:events[0],onOpen},watchSpace:{kind:'space' as const,item:spaces[0],onOpen},compact:{kind:'event' as const,item:events[0],compact:true,onOpen},compactSpace:{kind:'space' as const,item:spaces[0],compact:true,onOpen},emptyEvent:{kind:'event' as const,item:{...events[0],attendees:[],going:false},onOpen},emptySpace:{kind:'space' as const,item:{...spaces[0],visitors:[],saved:false},onOpen},space:{kind:'space' as const,item:spaces[0],onOpen},going:{kind:'event' as const,item:events[2],onOpen},
  community: { kind: 'event' as const, item: { ...events[0], spaceId: undefined, image: '', live: true, audience: 'public', latitude: 52.52, longitude: 13.38,
    attendees: [], going: false, listingSource: { name: 'Community Workshop', url: 'https://example.org/workshop' } }, onOpen },
};
