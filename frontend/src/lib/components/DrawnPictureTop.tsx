import { drawnBannerSrc, drawnPictureName, drawnPictureSrc, type DrawnPicture } from "#lib/drawn-pictures/drawn-picture";
import Lucide from "./Lucide";

/** The patterned band with the round picture on it. */
export default function DrawnPictureTop({ picture }: { picture: DrawnPicture | null }) {
  return <div className="drawn-top" data-component="DrawnPictureTop">
    <div className="drawn-band" aria-hidden="true" style={picture ? { backgroundImage: `url("${drawnBannerSrc(picture, 1760, 280)}")` } : undefined} />
    <div className="drawn-round">{picture
      ? <img src={drawnPictureSrc(picture)} alt={drawnPictureName(picture)} data-testid="drawn-picture" />
      : <span aria-hidden="true"><Lucide name="user-round" size={56} stroke={1.5} /></span>}</div>
  </div>;
}
