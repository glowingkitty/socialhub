import { PEOPLE_CHOICES, THING_CHOICES, type DrawnPicture } from "#lib/drawn-pictures/drawn-picture";

const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const pick = (list: DrawnPicture[], ids: (string | number)[]) => {
  const first = ids.map((id) => list.find((one, index) => index === id || ("thing" in one && one.thing === id))!);
  return [...first, ...list.filter((one) => !first.includes(one))];
};
/** The boards' order: owl, snail, rocket, sunflower; red curls, buzz cut, bob, turban. */
export const order = { things: pick(THING_CHOICES, ["owl", "snail", "rocket", "sunflower"]), people: pick(PEOPLE_CHOICES, [9, 16, 1, 8]) };

export default {
  order, seenBy: "Lena", turnsOnLockdown: true, onLockdownInfo: fire("lockdown"), onAddPicture: fire("photo"),
  onUse: (picture: DrawnPicture) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `use:${JSON.stringify(picture)}` })),
};
export const variants = {
  person: { saved: PEOPLE_CHOICES[9] },
  /** Changing it in the profile, with Lockdown mode already on. */
  profile: { saved: { thing: "fox", background: "plum" }, seenBy: undefined, turnsOnLockdown: false },
  saving: { busy: true },
  failed: { failed: true },
};
export const layout = "fill";
