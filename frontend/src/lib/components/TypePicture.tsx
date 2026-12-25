import { typePictureSrc, type PictureType } from "#lib/type-pictures";

/** The drawn picture for an event, space or project without one of its own. Decorative: the title beside it says what it is. */
export default function TypePicture({ type }: { type: PictureType }) {
  return <img src={typePictureSrc(type)} alt="" style={{ display: "block", width: "100%", height: "100%", objectFit: "cover" }} data-component="TypePicture" data-type={type} />;
}
