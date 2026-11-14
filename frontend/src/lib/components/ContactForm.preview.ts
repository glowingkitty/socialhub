const callbacks = { onSave: (contact: {name:string;email:string;phone:string;notes:string}) => document.dispatchEvent(new CustomEvent('preview-action',{detail:{action:'save',contact}})), onCancel: () => document.dispatchEvent(new CustomEvent('preview-action',{detail:'cancel'})) };
export default callbacks;
export const variants = { standard: callbacks };

export const layout='fill';
