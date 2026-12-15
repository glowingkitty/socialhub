const onSend=(text:string)=>window.dispatchEvent(new CustomEvent('preview-send-message',{detail:text}));
const onSticker=(sticker:{id:string})=>window.dispatchEvent(new CustomEvent('preview-send-sticker',{detail:sticker.id}));
export default {onSend,onSticker};
// voice: the sent recording lands on window.__sentVoice for the composer voice spec.
export const variants={voice:{onSend,onSticker,onSendVoice:async(file:{duration?:number;size:number;mime:string;pausesRemoved?:boolean})=>{(window as unknown as {__sentVoice?:unknown}).__sentVoice={duration:file.duration,size:file.size,mime:file.mime,pausesRemoved:file.pausesRemoved};},voiceChat:{id:"composer-preview",title:"Christopher"}},compact:{onSend,onSticker},disabled:{onSend,onSticker,disabled:true},
  // Guests: attach and microphone locked with the reason (a 3 s tooltip on tap, on mouse hover).
  toolbar:{onSend,onSticker,onSharePlace:()=>{},onSendFile:async()=>{},onSendVoice:async()=>{},voiceChat:{id:"composer-tools-preview",title:"Christopher"},
    mentions:true,schedules:{items:[],save:async()=>{},cancel:async()=>{}}},
  locked:{onSend,onSticker,onSendVoice:async()=>{},attachLockedReason:'Create a free account to send photos and files'}};
