import { ORIGINAL_EDIT, presetCrop, type PhotoEdit } from '#lib/photo-edit';

// An original stand-in photo: simple bands and a sun drawn here (no external media).
const photo = new Blob([`<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="900" viewBox="0 0 1200 900">
  <rect width="1200" height="520" fill="#7fb4d8"/><rect y="520" width="1200" height="380" fill="#4f7d4a"/>
  <rect y="640" width="1200" height="260" fill="#c9a66b"/><circle cx="860" cy="250" r="120" fill="#f2c14e"/>
  <rect x="180" y="380" width="260" height="260" fill="#c45a3c"/><rect x="240" y="300" width="140" height="80" fill="#7b2e1f"/>
</svg>`], { type: 'image/svg+xml' });
const action = (detail: string) => () => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
const edited: PhotoEdit = {
  ...ORIGINAL_EDIT, aspect: 'square', crop: presetCrop('square', 1200, 900), straighten: 4,
  brightness: 0.1, saturation: 0.2, warmth: 0.25, filter: 'vivid', filterStrength: 0.6,
};

export default { source: photo, fallbackSize: { width: 1200, height: 900 }, onCancel: action('cancel'), onDone: action('done') };
export const variants = {
  /** Re-editing: the saved settings of an earlier edit, on the original. */
  edited: { initial: edited },
  zoomed: { initial: { ...ORIGINAL_EDIT, crop: { x: 0.25, y: 0.25, width: 0.5, height: 0.5 } } },
  drawing: { initialTab: "draw" },
};
export const layout = 'fill';
