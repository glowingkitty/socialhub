/**
 * The own drawing instead of a picture, in Lockdown mode (docs/specs/drawn-pictures.md). The shared
 * core seals it in the private profile; this device keeps a sealed copy, always equally long, so it
 * shows at once on the next start. Native: AppModel+DrawnPicture.swift.
 */
import { backend } from "../backend";
import { REAL_BACKEND } from "../backend/mode";
import { demo } from "../demo";
import { me } from "../fixtures";
import { observable } from "../store";
import { privatePrefs } from "../secure-store";
import { drawnPictureOf, drawnPictureSrc, type DrawnPicture } from "./drawn-picture";

const KEY = "socialhub-drawn-picture-v1";
const LENGTH = 512;

function read(): DrawnPicture | null {
  try {
    return drawnPictureOf(JSON.parse(privatePrefs.get(KEY)?.trim() || "null"));
  } catch {
    return null;
  }
}
export const ownDrawing = observable<{ picture: DrawnPicture | null }>({ picture: read() });
/** The own drawing as an image address, or "". */
export const ownDrawingSrc = () => (ownDrawing.picture ? drawnPictureSrc(ownDrawing.picture) : "");

/** What this device shows from now on (the core or the demo decided it). */
export function showOwnDrawing(value: unknown) {
  const picture = drawnPictureOf(value);
  if (JSON.stringify(picture) !== JSON.stringify(ownDrawing.picture)) ownDrawing.picture = picture;
  const text = JSON.stringify(picture).padEnd(LENGTH);
  if (privatePrefs.get(KEY) !== text) privatePrefs.set(KEY, text);
  // The live backend does this with the real pictures (real.ts applyOwnAvatar).
  if (!REAL_BACKEND) demo.me.avatar = ownDrawingSrc() || me.avatar;
}

/** Use a drawing, or none. In the demo only this browser knows it. */
export async function saveOwnDrawing(picture: DrawnPicture | null) {
  const save = backend().drawnPicture;
  if (save) await save.set(picture);
  else showOwnDrawing(picture);
}
