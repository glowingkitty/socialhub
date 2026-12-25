import { PLACE_PICTURES, placePicture } from "#lib/place-pictures";
import Lucide from "./Lucide";

interface Props {
  /** The place's OpenStreetMap kind ("cafe", "tram stop"); an unknown one shows a plain point. */
  kind?: string;
  /** Diameter of the disc with the icon: 72 on a card, about 38 in a small tile. */
  size?: number;
  /** Any text that belongs to the place; moves the streets so neighbouring places don't look alike. */
  seed?: string;
}

/** A place without a photo: a coloured piece of map with an icon for its kind. Fills its frame. */
export default function PlaceKindPicture({ kind, size = 72, seed = "" }: Props) {
  const picture = placePicture(kind);
  const { ground, road, block, icon } = PLACE_PICTURES[picture];
  const x = [0, -70, 55, -30, 80][[...seed].reduce((sum, char) => sum + char.codePointAt(0)!, 0) % 5];
  return <span aria-hidden="true" data-component="PlaceKindPicture" data-kind={picture}
    style={{ position: "relative", display: "grid", placeItems: "center", width: "100%", height: "100%", overflow: "hidden", background: ground }}>
    <svg viewBox="0 0 640 320" preserveAspectRatio="xMidYMid slice" fill="none" stroke={road} style={{ position: "absolute", inset: 0, width: "100%", height: "100%" }}>
      <g transform={`translate(${x} ${Math.floor(x / 3)})`}>
        <path d="M-90 -60H120V70H-90ZM170 -60H300V60H170ZM420 -90H760V50H420ZM-90 130H90V250H-90ZM470 210H760V420H470ZM150 260H300V420H150Z" fill={block} stroke="none" opacity=".55" />
        <path d="M-100 300C60 210 190 260 320 190S560 60 760 90" strokeWidth="34" />
        <path d="M130 -60V420M410 -60C380 90 440 200 400 420M-100 98H760" strokeWidth="16" />
        <path d="M-100 190H130M560 -60V420M300 -60V98" strokeWidth="8" />
      </g>
    </svg>
    <span style={{ position: "relative", display: "grid", placeItems: "center", width: size, height: size, borderRadius: "50%", background: "#fff3e4", color: block, boxShadow: `0 ${Math.max(2, Math.floor(size / 12))}px ${Math.floor(size / 4)}px rgb(0 0 0 / .35)` }}>
      <Lucide name={icon} size={Math.round(size / 2)} stroke={2.1} />
    </span>
  </span>;
}
