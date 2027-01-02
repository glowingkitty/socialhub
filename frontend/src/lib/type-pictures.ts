/**
 * The refined design's drawn pictures (docs/ui/refined, `R2Fallback`): an event, space or
 * project without a picture of its own shows one for its type. Our own drawings, no media files.
 * Apple draws the same.
 */
import { curatedEntry } from "./interests";

const PICTURES = {
  crafts: { colour: "#a63c68", art: '<path d="M0 230C120 170 220 280 360 214S560 150 640 190V320H0Z" fill="#8a2f55"/><g transform="translate(250 40)"><path d="M70 0V130M130 0V130" stroke="#ffd166" stroke-width="16" stroke-linecap="round" transform="rotate(24 100 100)"/><circle cx="100" cy="150" r="82" fill="#ff8fa3"/><path d="M36 110C80 150 120 190 176 180M24 142C70 180 110 214 150 214M62 82C110 120 150 150 182 138" stroke="#ffe3e8" stroke-width="7" fill="none" stroke-linecap="round"/><path d="M170 196C240 250 300 180 390 222" stroke="#ff8fa3" stroke-width="8" fill="none" stroke-linecap="round"/></g>' },
  food: { colour: "#c4622d", art: '<circle cx="320" cy="330" r="270" fill="#a94f20"/><path d="M196 150H444C444 232 392 276 320 276S196 232 196 150Z" fill="#ffe3c2"/><ellipse cx="320" cy="150" rx="124" ry="26" fill="#f2b04c"/><circle cx="282" cy="146" r="15" fill="#d9443a"/><circle cx="334" cy="152" r="13" fill="#5f9e4a"/><circle cx="372" cy="144" r="12" fill="#d9443a"/><path d="M270 100Q252 78 270 54M320 96Q302 70 320 42M370 100Q352 78 370 54" stroke="#ffe3c2" stroke-width="9" fill="none" stroke-linecap="round"/>' },
  outdoors: { colour: "#2f7d86", art: '<circle cx="470" cy="96" r="50" fill="#ffd166"/><path d="M0 230L150 90L270 210L370 120L640 300V320H0Z" fill="#3f9a72"/><path d="M0 270C160 210 300 300 640 236V320H0Z" fill="#256b4d"/><g fill="#15493a"><path d="M118 176L150 246H86Z"/><path d="M118 146L142 206H94Z"/><path d="M214 196L240 262H188Z"/></g>' },
  music: { colour: "#5a3f9c", art: '<circle cx="320" cy="170" r="128" fill="#2a1a57"/><circle cx="320" cy="170" r="100" fill="none" stroke="#7d62c9" stroke-width="5"/><circle cx="320" cy="170" r="74" fill="none" stroke="#7d62c9" stroke-width="5"/><circle cx="320" cy="170" r="42" fill="#ff9f6e"/><circle cx="320" cy="170" r="9" fill="#2a1a57"/><g fill="#ffd166"><rect x="70" y="150" width="16" height="80" rx="8"/><rect x="100" y="110" width="16" height="140" rx="8"/><rect x="130" y="170" width="16" height="50" rx="8"/><rect x="494" y="170" width="16" height="50" rx="8"/><rect x="524" y="110" width="16" height="140" rx="8"/><rect x="554" y="150" width="16" height="80" rx="8"/></g>' },
  games: { colour: "#24508f", art: '<path d="M0 0H640V320H0Z" fill="#24508f"/><g transform="rotate(-12 270 170)"><rect x="190" y="90" width="150" height="150" rx="30" fill="#fff3e4"/><g fill="#d9443a"><circle cx="228" cy="128" r="14"/><circle cx="302" cy="128" r="14"/><circle cx="265" cy="165" r="14"/><circle cx="228" cy="202" r="14"/><circle cx="302" cy="202" r="14"/></g></g><g transform="rotate(16 430 190)"><rect x="376" y="130" width="112" height="112" rx="24" fill="#ffd166"/><g fill="#24508f"><circle cx="410" cy="164" r="11"/><circle cx="454" cy="208" r="11"/></g></g>' },
  tech: { colour: "#0f5f63", art: '<g stroke="#2f9b97" stroke-width="7" fill="none"><path d="M0 90H170L210 130H250M0 230H150L190 200H250M640 80H480L440 130H390M640 240H500L450 200H390M320 0V80M320 320V250"/></g><rect x="234" y="80" width="172" height="172" rx="34" fill="#f6b18e"/><rect x="268" y="114" width="104" height="104" rx="20" fill="#0b3f43"/><path d="M300 146L322 166L300 186M330 190H350" stroke="#f6b18e" stroke-width="10" fill="none" stroke-linecap="round" stroke-linejoin="round"/>' },
  learning: { colour: "#8a6a1f", art: '<path d="M320 118C270 84 200 82 140 98V248C200 234 270 236 320 268C370 236 440 234 500 248V98C440 82 370 84 320 118Z" fill="#fff3e4"/><path d="M320 118V268" stroke="#d9b45a" stroke-width="7"/><path d="M176 134C214 126 252 130 284 146M176 168C214 160 252 164 284 180M356 146C388 130 426 126 464 134M356 180C388 164 426 160 464 168" stroke="#d9b45a" stroke-width="8" fill="none" stroke-linecap="round"/><circle cx="320" cy="54" r="24" fill="#ffd166"/>' },
  community: { colour: "#3d7a4a", art: '<g><circle cx="200" cy="170" r="46" fill="#ffd166"/><path d="M110 320C110 250 150 226 200 226S290 250 290 320Z" fill="#ffd166"/><circle cx="440" cy="170" r="46" fill="#ff8f8f"/><path d="M350 320C350 250 390 226 440 226S530 250 530 320Z" fill="#ff8f8f"/><circle cx="320" cy="130" r="56" fill="#fff3e4"/><path d="M210 320C210 236 256 202 320 202S430 236 430 320Z" fill="#fff3e4"/></g>' },
} as const;
export type PictureType = keyof typeof PICTURES;
export const PICTURE_TYPES = Object.keys(PICTURES) as PictureType[];

/** The picture as an image source (640 × 320, shown with `object-fit: cover`). */
export function typePictureSrc(type: PictureType): string {
  const { colour, art } = PICTURES[type];
  return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="640" height="320" viewBox="0 0 640 320"><rect width="640" height="320" fill="${colour}"/>${art}</svg>`)}`;
}
export const typePictureColour = (type: PictureType): string => PICTURES[type].colour;

/** Behind white words: two of the colours take their picture's darker tone, for contrast. */
export const topicColour = (type: PictureType): string => ({ food: "#a94f20", outdoors: "#28707a" } as Partial<Record<PictureType, string>>)[type] ?? PICTURES[type].colour;

/** Interest category (interests/catalog.json) → picture. */
const BY_INTEREST: Record<string, PictureType> = {
  crafts: "crafts", creative: "crafts", food: "food", outdoors: "outdoors", sports: "outdoors", fitness: "outdoors",
  music: "music", games: "games", tech: "tech", learning: "learning", culture: "learning",
};
/** The picture a category of the interest catalogue belongs to. */
export const pictureOfCategory = (category: string): PictureType => BY_INTEREST[category] ?? "community";
/** Words in a stored type, in the order they decide: a repair café is about repairing, not coffee. */
const BY_WORD: [RegExp, PictureType][] = [
  [/repair|craft|\bart\b|\barts?\b|studio|atelier|werkstatt/i, "crafts"],
  [/maker|makespace|hack|fab\s*-?\s*lab|tech|coding/i, "tech"],
  [/garden|outdoor|\bpark\b|nature|sport|hik|climb/i, "outdoors"],
  [/music|youth|concert|dance/i, "music"],
  [/game|chess/i, "games"],
  [/caf[eé]|food|supper|kitchen|dinner|drink/i, "food"],
  [/librar|learn|book|language|school|museum/i, "learning"],
];

/** The type's picture: from the stored type's words, then from the first tag that says something. */
export function pictureType(item: { category?: string; interests?: string[] }): PictureType {
  const word = BY_WORD.find(([words]) => words.test(item.category ?? ""));
  if (word) return word[1];
  for (const id of item.interests ?? []) {
    const type = BY_INTEREST[curatedEntry(id)?.category ?? ""];
    if (type) return type;
  }
  return "community";
}
