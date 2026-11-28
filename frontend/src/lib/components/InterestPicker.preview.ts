import type { OwnInterest } from "#lib/interests";
import { demoTagCheck } from "#lib/interests";

const fire = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const value: OwnInterest[] = [
  { key: "design", visibility: "public" },
  { key: "outdoors", visibility: "public" },
  { key: "climbing", visibility: "private" },
  { key: "custom:Sourdough baking", visibility: "private" },
];

export default {
  value,
  onChange: (next: OwnInterest[]) => fire(`change:${next.map((item) => `${item.key}=${item.visibility}`).join(",")}`),
  checkTag: async (tag: string) => {
    const result = demoTagCheck(tag);
    return result.ok ? { ok: true, tag } : result;
  },
};
export const variants = {
  empty: { value: [] },
  synonymSearch: { initialQuery: "bouldering" },
  customTag: { initialQuery: "Lindy hop socials" },
  guest: { allowPublic: false },
  gathering: { mode: "gathering", value: [{ key: "cycling", visibility: "public" }, { key: "repair", visibility: "public" }] },
};
