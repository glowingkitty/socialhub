import { portraitPicture, widePicture } from "./profile-image-preview";

const change = (point: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `change:${JSON.stringify(point)}` }));

export default { src: portraitPicture, shape: "picture", point: { x: 0.5, y: 0.5, zoom: 1 }, onChange: change, label: "Crop your private photo", alt: "Your private photo" };
export const variants = {
  /** A background: the header's wide frame with its curved bottom edge. */
  header: { src: widePicture, shape: "header", point: { x: 0.5, y: 0.5, zoom: 1 }, onChange: change, label: "Crop your public background", alt: "Your public background" },
  /** A wide picture cropped to a square, zoomed in towards the top left. */
  pictureZoomed: { src: widePicture, point: { x: 0.2, y: 0.3, zoom: 2 } },
  disabled: { disabled: true },
};
