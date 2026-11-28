import { landscapePicture, portraitPicture } from "./profile-image-preview";

const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = {
  onChoose: (file: File) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `choose:${file.name}` })),
  onSave: fire("save"), onRemove: fire("remove"), onSkip: fire("skip"), onContinue: fire("continue"),
};

export default { kind: "private", state: { step: "empty" }, ...callbacks };
export const variants = {
  privateChosen: { state: { step: "chosen", preview: portraitPicture } },
  privateChecking: { state: { step: "checking", preview: portraitPicture } },
  privateNoFace: { state: { step: "rejected", preview: portraitPicture, reason: "no_face" } },
  privateAi: { state: { step: "rejected", preview: portraitPicture, reason: "ai_generated" } },
  privateDone: { state: { step: "done", preview: portraitPicture } },
  public: { kind: "public", state: { step: "empty" }, ...callbacks },
  publicChecking: { kind: "public", state: { step: "checking", preview: landscapePicture }, ...callbacks },
  publicDoneAi: { kind: "public", state: { step: "done", preview: landscapePicture, ai: true }, ...callbacks },
};
