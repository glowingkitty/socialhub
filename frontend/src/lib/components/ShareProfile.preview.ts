import { me, people } from '#lib/fixtures';
const onClose=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'close'}));
export default { person: me, onClose };
export const variants = { marco: { person: people[0], onClose } };

export const layout='fill';
