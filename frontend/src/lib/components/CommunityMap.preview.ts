import {events,spaces} from '#lib/fixtures';
const onSelect=(id:string)=>window.dispatchEvent(new CustomEvent('preview-map-select',{detail:id}));
export default {kind:'event' as const,items:events,onSelect};
const baseVariants={compact:{kind:'event' as const,items:events,onSelect},spaces:{kind:'space' as const,items:spaces,onSelect},selected:{kind:'event' as const,items:events,selectedId:'crafting',onSelect},empty:{kind:'event' as const,items:[],onSelect}};

const venue = { latitude: 52.5132, longitude: 13.4537, venue: "Workshop" };
export const stackedEvents = [
  { ...events[0], ...venue, id: "evening", title: "Evening repair", startsAt: "2027-01-08T17:00:00Z", date: "Fri, Jan 8", time: "18:00" },
  { ...events[0], ...venue, id: "morning", title: "Morning repair", startsAt: "2027-01-08T09:00:00Z", date: "Fri, Jan 8", time: "10:00" },
];
const onOpenCluster = (items: { id: string }[]) =>
  window.dispatchEvent(new CustomEvent("preview-map-cluster", { detail: items.map(item => item.id) }));
export const variants = {
  ...baseVariants,
  stacked: { kind: "event" as const, items: stackedEvents, expanded: true, onSelect, onOpenCluster },
  stackedSpaces: { kind: "space" as const, expanded: true, onSelect, onOpenCluster, items: [
    { ...spaces[0], id: "makers", title: "Makers studio" },
    { ...spaces[0], id: "repair", title: "Repair studio" },
  ] },
  separable: { kind: "event" as const, expanded: true, onSelect, onOpenCluster,
    items: [stackedEvents[0], { ...stackedEvents[1], longitude: 13.4539 }] },
};
