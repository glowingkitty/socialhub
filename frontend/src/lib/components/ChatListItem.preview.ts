import {conversations} from '#lib/fixtures';
import type {ChatMedia, Conversation} from '#lib/types';
const onOpen=()=>window.dispatchEvent(new CustomEvent('preview-open-chat'));
// Voice messages as the last message (docs/specs/voice-transcription.md "Previews").
const voice=(seconds:number,text?:string):ChatMedia=>({kind:'audio',width:1,height:1,duration:seconds,mime:'audio/mp4',...(text?{transcript:{text,lang:'en'}}:{})});
const voiceChat=(authorId:string,media:ChatMedia):Conversation=>({id:'voice',title:'Lena',personIds:['lena'],unread:authorId==='me'?0:1,messages:[{id:'voice-last',authorId,text:'',time:'10:41',media:[media]}]});
const said='Hey, are we still meeting at the workshop on Friday? I can bring the soldering station and the little lamp, just tell me when.';
export default {conversation:conversations[0],onOpen};
const withLast = (id: string, last: Partial<Conversation["messages"][number]>) => ({
  conversation: { ...voiceChat("lena", voice(12)), id, messages: [{ id, authorId: "lena", text: "", time: "10:41", ...last }] }, onOpen,
});
const withSummaries = voiceChat("lena", voice(7, said));
withSummaries.messages.push(
  { id: "message-summary", authorId: "lena", text: "AI summary", time: "10:42",
    messageSummary: { target: "voice-last", part: "voice-0", text: "Incorrect time.", model: "apple" } },
  { id: "call-summary", authorId: "lena", text: "AI summary of the call", time: "10:43",
    callSummary: { call: "call-id", bullets: ["An unrelated call."], model: "gemma-4-e2b" } },
);
export const variants={watch:{conversation:conversations[0],onOpen},compact:{conversation:conversations[0],compact:true,onOpen},selected:{conversation:conversations[0],selected:true,onOpen},read:{conversation:conversations[1],onOpen},group:{conversation:conversations[2],onOpen},empty:{conversation:{id:'new',title:'Lena',personIds:['lena'],unread:0,messages:[]},onOpen},pendingPreview:{conversation:{id:'loading',title:'Lena',personIds:['lena'],unread:0,messages:[],listSequence:4,previewPending:true},onOpen},
  older: withLast("older", { text: "Bring the little lamp", sentAt: "2026-10-23T09:30:00Z" }),
  photoCaption: withLast("photo", { text: "Look at this", media: [{ kind: "image", width: 4, height: 3 }] }),
  videoOnly: withLast("video", { media: [{ kind: "video", width: 16, height: 9 }] }),
  fileCaption: withLast("file", { text: "Workshop plan", media: [{ kind: "file", width: 1, height: 1, filename: "plan.pdf" }] }),
  copiesDiffer: withLast("copiesDiffer", { text: "", deleted: true, copiesDiffer: true }),
  deleted: withLast("deleted", { text: "This message was deleted", deleted: true }),
  voiceWithSummaries: { conversation: withSummaries, onOpen },
  voiceTranscript:{conversation:voiceChat('lena',voice(7,said)),onOpen},voiceMine:{conversation:voiceChat('me',voice(23,'Bin gleich da, bring bitte die Gießkanne mit.')),onOpen},voiceUntranscribed:{conversation:voiceChat('lena',voice(12)),onOpen}};
