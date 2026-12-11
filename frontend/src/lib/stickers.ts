/**
 * Demo sticker packs (local fixtures). The artwork in /static/stickers is original,
 * drawn for this prototype as simple SVGs.
 *
 * i18n-ignore-file: the English `title`/`alt` here are the stable description sent with a sticker
 * message (and the fallback); the UI shows the catalog's `stickers.*` keys through
 * `stickerPackTitle` / `stickerAltText`.
 */
import { t, type MessageKey, type MessageParams } from "./i18n";
import type { MessageSticker } from "./types";
import { demoSticker } from "./media";

/** A catalog key whose message takes no values (so `t(key)` needs no second argument). */
export type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

export interface StickerPack {
  id: string;
  title: string;
  stickers: MessageSticker[];
}

/** Built-in sticker id → its description in the catalog. */
const ALT_KEYS = new Map<string, PlainKey>();

/** Built-in pack id → its name in the catalog. */
const TITLE_KEYS = new Map<string, PlainKey>();

const pack = (id: string, title: string, titleKey: PlainKey, items: [string, string, PlainKey][]): StickerPack => (TITLE_KEYS.set(id, titleKey), {
  id,
  title,
  stickers: items.map(([sticker, alt, altKey]) => {
    ALT_KEYS.set(`${id}/${sticker}`, altKey);
    return { id: `${id}/${sticker}`, pack: id, src: demoSticker(`${id}/${sticker}`), alt };
  }),
});

export const STICKER_PACKS: StickerPack[] = [
  pack("hello", "Hello & thanks", "stickers.packHello", [
    ["hi", "Hi!", "stickers.altHelloHi"],
    ["wave", "Waving hello", "stickers.altHelloWave"],
    ["thanks", "Thank you!", "stickers.altHelloThanks"],
    ["coffee", "Coffee soon?", "stickers.altHelloCoffee"],
    ["yay", "Yay!", "stickers.altHelloYay"],
    ["see-you", "See you!", "stickers.altHelloSeeYou"],
  ]),
  pack("garden", "Garden friends", "stickers.packGarden", [
    ["sprout", "Happy sprout", "stickers.altGardenSprout"],
    ["sun", "Sunny day", "stickers.altGardenSun"],
    ["flower", "For you", "stickers.altGardenFlower"],
    ["bee", "Busy bee", "stickers.altGardenBee"],
    ["snail", "Slow and steady", "stickers.altGardenSnail"],
    ["can", "Water the plants", "stickers.altGardenCan"],
  ]),
  pack("makers", "Maker night", "stickers.packMakers", [
    ["bulb", "Bright idea", "stickers.altMakersBulb"],
    ["gear", "Fix it together", "stickers.altMakersGear"],
    ["robot", "Beep boop", "stickers.altMakersRobot"],
    ["rocket", "Ship it", "stickers.altMakersRocket"],
    ["solder", "Hot glue time", "stickers.altMakersSolder"],
    ["heart-bolt", "Made with love", "stickers.altMakersHeartBolt"],
  ]),
];

/** A pack's name as shown: built-in packs in the UI language, people's own packs as written. */
export function stickerPackTitle(pack: Pick<StickerPack, "id" | "title">) {
  const key = TITLE_KEYS.get(pack.id);
  return key ? t(key) : pack.title;
}
/** A sticker's description as shown: built-in stickers in the UI language, others as sent. */
export function stickerAltText(sticker: Pick<MessageSticker, "id" | "alt">) {
  const key = ALT_KEYS.get(sticker.id);
  return key ? t(key) : sticker.alt;
}
