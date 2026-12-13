const onSend=(text:string)=>window.dispatchEvent(new CustomEvent('preview-send-message',{detail:text}));
const onSticker=(sticker:{id:string})=>window.dispatchEvent(new CustomEvent('preview-send-sticker',{detail:sticker.id}));
export default {onSend,onSticker};
export const variants={voice:{onSend,onSticker,onSendVoice:async()=>{},voiceChat:{id:"composer-preview",title:"Christopher"}},compact:{onSend,onSticker},disabled:{onSend,onSticker,disabled:true},
  // Guests: attach and microphone locked with the reason (a 3 s tooltip on tap, on mouse hover).
  toolbar:{onSend,onSticker,onSharePlace:()=>{},onSendFile:async()=>{},onSendVoice:async()=>{},voiceChat:{id:"composer-tools-preview",title:"Christopher"},
    mentions:true,schedules:{items:[],save:async()=>{},cancel:async()=>{}}},
  locked:{onSend,onSticker,onSendVoice:async()=>{},attachLockedReason:'Create a free account to send photos and files'}};
