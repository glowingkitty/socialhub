/**
 * Preview pictures for the profile image picker: simple original SVG drawings made by this
 * code (listed in docs/reports/media-inventory.md), never photos.
 */
const svg = (body: string) => `data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="480" height="600" viewBox="0 0 480 600">${body}</svg>`)}`;

/** Head and shoulders on a blue background (portrait, so the avatar crops it to a circle). */
export const portraitPicture = svg(
  '<rect width="480" height="600" fill="rgb(90,150,210)"/>' +
  '<path d="M60 600c10-130 90-200 180-200s170 70 180 200Z" fill="#3b4a6b"/>' +
  '<ellipse cx="240" cy="270" rx="100" ry="120" fill="rgb(224,172,105)"/>' +
  '<path d="M140 250c0-90 50-130 100-130s100 40 100 130c-30-50-70-60-100-60s-70 10-100 60Z" fill="#5a3b28"/>',
);
/** Hills under an evening sky (landscape). */
export const landscapePicture = svg(
  '<rect width="480" height="600" fill="#f2b880"/>' +
  '<circle cx="330" cy="230" r="60" fill="#fff1c9"/>' +
  '<path d="M0 380c90-60 170-70 250-30s150 40 230 0V600H0Z" fill="#6f8f5a"/>' +
  '<path d="M0 460c110-40 220-30 300 0s130 20 180 0V600H0Z" fill="#45663e"/>',
);
/**
 * A wide test card (1600 × 1000) for the crop editor: four coloured quadrants, a centre circle
 * and a white cross, so where the crop lands is easy to see.
 */
export const widePicture = `data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="1600" height="1000" viewBox="0 0 1600 1000">` +
  '<rect width="800" height="500" fill="#d9534f"/><rect x="800" width="800" height="500" fill="#4f8fd9"/>' +
  '<rect y="500" width="800" height="500" fill="#5cb85c"/><rect x="800" y="500" width="800" height="500" fill="#f0ad4e"/>' +
  '<circle cx="800" cy="500" r="220" fill="#fff6e0"/><path d="M790 0h20v1000h-20zM0 490h1600v20H0z" fill="#fff"/></svg>')}`;
