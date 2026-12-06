import {conversations} from '#lib/fixtures';
const onOpen=()=>window.dispatchEvent(new CustomEvent('preview-open-chat'));
export default {conversation:conversations[0],onOpen};
export const variants={watch:{conversation:conversations[0],onOpen},compact:{conversation:conversations[0],compact:true,onOpen},selected:{conversation:conversations[0],selected:true,onOpen},read:{conversation:conversations[1],onOpen},group:{conversation:conversations[2],onOpen},empty:{conversation:{id:'new',title:'Lena',personIds:['lena'],unread:0,messages:[]},onOpen},pendingPreview:{conversation:{id:'loading',title:'Lena',personIds:['lena'],unread:0,messages:[],listSequence:4,previewPending:true},onOpen}};
