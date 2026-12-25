import type { LucideName } from "./design/generated/lucide";
import type { PlainKey } from "./gatherings";
import { t } from "./i18n";

/**
 * The types a space can be given (owner decision, 25 December 2026): a physical place run by a
 * community, open to people, where one can drop in regularly. `value` is what is stored in
 * `category`; other stored types stay and are shown as they are.
 */
export const SPACE_TYPES: { value: string; icon: LucideName; label: PlainKey }[] = [
  { value: "Makerspace", icon: "hammer", label: "spaces.typeMakerspace" }, // i18n-ignore: stored value
  { value: "Community centre", icon: "heart-handshake", label: "spaces.typeCommunityCentre" }, // i18n-ignore: stored value
  { value: "Library", icon: "library", label: "spaces.typeLibrary" }, // i18n-ignore: stored value
  { value: "Community café", icon: "coffee", label: "spaces.typeCommunityCafe" }, // i18n-ignore: stored value
  { value: "Repair café", icon: "wrench", label: "spaces.typeRepairCafe" }, // i18n-ignore: stored value
  { value: "Community garden", icon: "sprout", label: "spaces.typeCommunityGarden" }, // i18n-ignore: stored value
  { value: "Youth and culture", icon: "music", label: "spaces.typeYouthCulture" }, // i18n-ignore: stored value
  { value: "Art studio", icon: "palette", label: "spaces.typeArtStudio" }, // i18n-ignore: stored value
];

const typeOf = (category: string) => SPACE_TYPES.find(({ value }) => value.toLowerCase() === category.trim().toLowerCase());
/** A known type in the reader's language, anything else as stored. */
export function spaceTypeLabel(category: string): string {
  const type = typeOf(category);
  return type ? t(type.label) : category;
}
/** The choices for a form or filter; a stored type outside the list stays choosable. */
export function spaceTypeChoices(current = "") {
  const list = SPACE_TYPES.map(({ value, icon, label }) => ({ id: value, icon, label: t(label) }));
  return current.trim() && !typeOf(current) ? [{ id: current, icon: "door-open" as const, label: current }, ...list] : list;
}
/** Does a stored type belong to one of the chosen ones? Older spellings count where they mean the same ("Hackerspace" is a makerspace). */
export function matchesSpaceTypes(category: string, types: string[]): boolean {
  if (!types.length) return true;
  const known = typeOf(category)?.value ?? (/hacker|hack\s*&|maker|fab\s*-?lab/i.test(category) ? SPACE_TYPES[0].value : category);
  return types.includes(known);
}
/** The stored spelling of a known type ("library" → "Library"). */
export const storedSpaceType = (category: string) => typeOf(category)?.value ?? category;
