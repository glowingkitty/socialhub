import {events,spaces} from '#lib/fixtures';
const onOpen=()=>window.dispatchEvent(new CustomEvent('preview-open'));
/** A picture the event brings itself (demo photos are switched off in previews). */
const ownPicture=`data:image/svg+xml,${encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="800" height="450"><rect width="800" height="450" fill="#3d7a8c"/><circle cx="400" cy="225" r="130" fill="#e9b44c"/></svg>')}`;
export default {kind:'event' as const,item:events[0],onOpen};
const LONG='End-to-End Encryption is not the End of the Story: Security and Privacy Issues in Signal, WhatsApp & Co.';
export const variants={longEvent:{kind:'event' as const,item:{...events[0],title:LONG},onOpen},longSpace:{kind:'space' as const,item:{...spaces[0],title:LONG},onOpen},watchEvent:{kind:'event' as const,item:events[0],onOpen},watchSpace:{kind:'space' as const,item:spaces[0],onOpen},compact:{kind:'event' as const,item:events[0],compact:true,onOpen},compactSpace:{kind:'space' as const,item:spaces[0],compact:true,onOpen},emptyEvent:{kind:'event' as const,item:{...events[0],attendees:[],going:false},onOpen},emptySpace:{kind:'space' as const,item:{...spaces[0],visitors:[],saved:false},onOpen},space:{kind:'space' as const,item:spaces[0],onOpen},going:{kind:'event' as const,item:events[2],onOpen},
  ai: { kind: 'event' as const, item: { ...events[0], ai: true, live: true, image: ownPicture }, onOpen },
  community: { kind: 'event' as const, item: { ...events[0], spaceId: undefined, image: '', live: true, audience: 'public', latitude: 52.52, longitude: 13.38,
    attendees: [], going: false, listingSource: { name: 'Community Workshop', url: 'https://example.org/workshop' } }, onOpen },
};
