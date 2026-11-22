import { sampleContact, sampleWhatsApp } from '#lib/components/contact-fixtures';
export default {personId:'amina'};
export const variants={originAbout:{personId:'lena',initialTab:'About me'},following:{personId:'jonas'},own:{personId:'me'},connected:{personId:'marco'},public:{personId:'marco',publicView:true},about:{personId:'marco',initialTab:'About me'},mutual:{personId:'marco',initialTab:'We both have met'},events:{personId:'marco',initialTab:'Events'},projects:{personId:'marco',initialTab:'Projects'},contact:{contact:structuredClone(sampleContact)},contactInvite:{contact:structuredClone(sampleContact),initialTab:'Posts'},closeFriendContact:{contact:{...structuredClone(sampleContact),closeFriend:true,accounts:[structuredClone(sampleWhatsApp)]}}};
export const layout='fill';
