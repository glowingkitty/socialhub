const onSend=(text:string)=>window.dispatchEvent(new CustomEvent('preview-send-message',{detail:text}));
const onSticker=(sticker:{id:string})=>window.dispatchEvent(new CustomEvent('preview-send-sticker',{detail:sticker.id}));
export default {onSend,onSticker};
export const variants={compact:{onSend,onSticker},disabled:{onSend,onSticker,disabled:true}};
