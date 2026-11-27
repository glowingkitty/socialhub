const onClose=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'close'}));
const onSend=async()=>{document.dispatchEvent(new CustomEvent('preview-action',{detail:'send'}));};
export default {kind:'post',encrypted:true,onSend,onClose};
export const variants={publicPost:{kind:'post',encrypted:false,onSend,onClose},profile:{kind:'profile',encrypted:false,onSend,onClose},message:{kind:'message',encrypted:true,onSend,onClose}};
