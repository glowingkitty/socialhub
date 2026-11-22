const onEmoji=(char:string)=>window.dispatchEvent(new CustomEvent('preview-emoji',{detail:char}));
const onSticker=(sticker:{id:string})=>window.dispatchEvent(new CustomEvent('preview-sticker',{detail:sticker.id}));
export default {id:'emoji-panel-preview',open:true,onEmoji,onSticker};
export const variants={desktop:{id:'emoji-panel-preview',open:true,onEmoji,onSticker,keepFocus:true}};
