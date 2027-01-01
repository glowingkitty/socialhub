import { landscapePicture, portraitPicture } from "./profile-image-preview";
import { signupProgress } from "#lib/signup-steps";
import { me } from "#lib/fixtures";
import { drawnPictureOf, drawnPictureSrc } from "#lib/drawn-pictures/drawn-picture";

const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = {
  onChoose: (file: File) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `choose:${file.name}` })),
  onSave: fire("save"), onRemove: fire("remove"), onCancel: fire("cancel"), onContinue: fire("continue"),
};
/** A brand-new account: username only, no pictures yet, the generated background. */
const person = { ...structuredClone(me), handle: "alex.rivers", name: "alex.rivers", privateName: undefined, avatar: "", cover: "", background: null, publicAvatar: undefined, publicBackground: undefined, tagline: "", homeCity: undefined, location: "", country: undefined };
const name = {
  name: "", nameError: "", saving: false,
  onNameChange: (value: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `name:${value}` })),
};
const publicStep = { kind: "public", person, ...callbacks, onSkip: fire("skip") };

export default { kind: "private", person, state: { step: "empty" }, ...callbacks, ...name, lockdown: false, onRatherNot: fire("rather-not") };
export const variants = {
  privateNamed: { name: "Christopher" },
  /** After signing up as a guest: the name entered then is kept and editable. */
  privateFromGuest: { name: "Marco", step: signupProgress("private") },
  privateNameMissing: { nameError: "Add the name you introduce yourself with." },
  privateSaving: { name: "Christopher", saving: true },
  privateCropping: { name: "Christopher", state: { step: "cropping", preview: portraitPicture, point: { x: 0.5, y: 0.5, zoom: 1 }, fresh: true } },
  privateChecking: { name: "Christopher", state: { step: "checking", preview: portraitPicture } },
  privateNoFace: { state: { step: "rejected", preview: portraitPicture, reason: "no_face" } },
  privateDone: { name: "Christopher", state: { step: "done", preview: portraitPicture } },
  /** Lockdown on: name and photo optional, no "rather not" button. */
  privateLockdown: { lockdown: true },
  /** Lockdown on: a drawing instead of a photo, to choose and then chosen. */
  privateDraw: { lockdown: true, onDraw: fire("draw"), drawing: "" },
  privateDrawn: { lockdown: true, onDraw: fire("draw"), drawing: drawnPictureSrc(drawnPictureOf({ thing: "cupcake", background: "teal" })!) },
  public: { ...publicStep, state: { step: "empty" } },
  publicChecking: { ...publicStep, state: { step: "checking", preview: landscapePicture } },
  publicDone: { ...publicStep, state: { step: "done", preview: landscapePicture } },
};
