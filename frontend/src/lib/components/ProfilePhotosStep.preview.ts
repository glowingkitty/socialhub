import { landscapePicture, portraitPicture } from "./profile-image-preview";
import { signupProgress } from "#lib/signup-steps";

const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = {
  onChoose: (file: File) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `choose:${file.name}` })),
  onSave: fire("save"), onRemove: fire("remove"), onCancel: fire("cancel"), onContinue: fire("continue"),
};
const name = {
  name: "", nameError: "", saving: false,
  onNameChange: (value: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `name:${value}` })),
};
const publicStep = { kind: "public", ...callbacks, onSkip: fire("skip") };

export default { kind: "private", state: { step: "empty" }, ...callbacks, ...name };
export const variants = {
  privateNamed: { name: "Christopher" },
  /** After signing up as a guest: the name entered then is kept and editable. */
  privateFromGuest: { name: "Marco", step: signupProgress("private") },
  privateNameMissing: { nameError: "Add the name you introduce yourself with." },
  privateSaving: { name: "Christopher", saving: true },
  privateCropping: { name: "Christopher", state: { step: "cropping", preview: portraitPicture, point: { x: 0.5, y: 0.5, zoom: 1 }, fresh: true } },
  privateChecking: { name: "Christopher", state: { step: "checking", preview: portraitPicture } },
  privateNoFace: { state: { step: "rejected", preview: portraitPicture, reason: "no_face" } },
  privateAi: { state: { step: "rejected", preview: portraitPicture, reason: "ai_generated" } },
  privateDone: { name: "Christopher", state: { step: "done", preview: portraitPicture } },
  public: { ...publicStep, state: { step: "empty" } },
  publicChecking: { ...publicStep, state: { step: "checking", preview: landscapePicture } },
  publicDoneAi: { ...publicStep, state: { step: "done", preview: landscapePicture, ai: true } },
};
