import {people} from '#lib/fixtures';
import {placeholderAvatar} from '#lib/contact-cards';
export default {person:structuredClone(people[0]),mode:'background',onOpen:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'profile'}))};
const contact = { ...structuredClone(people[0]), id: "contact:sample", name: "Robin", cover: "" };
export const variants={
  people: { person: { ...contact, name: "Robin Lee" }, firstNameOnly: true },
  peopleCompact: { person: { ...contact, name: "Robin Lee" }, firstNameOnly: true, compact: true },
  contactBackground: { person: { ...contact, cover: people[0].cover }, mode: 'portrait' },
  contactPlaceholder: { person: contact, mode: 'portrait' },
  // No profile picture: the initials avatar fills the card the same way.
  contactInitials: { person: { ...contact, avatar: placeholderAvatar("Robin"), cover: people[0].cover }, mode: 'portrait' },
  // A public directory entry without photo or background: generated avatar and background.
  directoryNoPicture: { person: { ...structuredClone(people[3]), id: "author:sample", name: "Sam", avatar: "", cover: "" }, mode: 'portrait' },
  // Refined design (docs/ui/refined): the small line under the name.
  note: { person: { ...contact, name: 'Christopher Lee' }, mode: 'portrait', firstNameOnly: true, note: 'Host' },
  noteLong: { person: { ...contact, name: 'Christopher Lee' }, mode: 'portrait', firstNameOnly: true, note: 'Neighbourhood Garden and Repair Café Kreuzberg' },
  dummy:{dummy:true},public:{person:structuredClone(people[3])},private:{variant:'private'},portrait:{variant:'portrait'},portraitReveal:{mode:'portrait'},privateReveal:{variant:'private',mode:'portrait'},nickname:{person:{...structuredClone(people[3]),name:'Moss'}},chosenName:{person:{...structuredClone(people[4]),name:'Jo & the bicycles'}}};
