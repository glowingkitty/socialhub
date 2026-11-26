import {people} from '#lib/fixtures';
export default {person:structuredClone(people[0]),mode:'background',onOpen:()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'profile'}))};
export const variants={dummy:{dummy:true},public:{person:structuredClone(people[3])},private:{variant:'private'},portrait:{variant:'portrait'},portraitReveal:{mode:'portrait'},privateReveal:{variant:'private',mode:'portrait'},nickname:{person:{...structuredClone(people[3]),name:'Moss'}},chosenName:{person:{...structuredClone(people[4]),name:'Jo & the bicycles'}}};
