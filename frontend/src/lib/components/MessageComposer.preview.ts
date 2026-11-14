const onSend=(text:string)=>window.dispatchEvent(new CustomEvent('preview-send-message',{detail:text}));
export default {onSend};
export const variants={compact:{onSend},disabled:{onSend,disabled:true}};
