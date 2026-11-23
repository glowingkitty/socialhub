/**
 * Demo sticker packs (local fixtures). The artwork in /static/stickers is original,
 * drawn for this prototype as simple SVGs.
 */
import type { MessageSticker } from "./types";
import { demoSticker } from "./media";

export interface StickerPack {
  id: string;
  title: string;
  stickers: MessageSticker[];
}

const pack = (id: string, title: string, items: [string, string][]): StickerPack => ({
  id,
  title,
  stickers: items.map(([sticker, alt]) => ({ id: `${id}/${sticker}`, pack: id, src: demoSticker(`${id}/${sticker}`), alt })),
});

export const STICKER_PACKS: StickerPack[] = [
  pack("hello", "Hello & thanks", [
    ["hi", "Hi!"],
    ["wave", "Waving hello"],
    ["thanks", "Thank you!"],
    ["coffee", "Coffee soon?"],
    ["yay", "Yay!"],
    ["see-you", "See you!"],
  ]),
  pack("garden", "Garden friends", [
    ["sprout", "Happy sprout"],
    ["sun", "Sunny day"],
    ["flower", "For you"],
    ["bee", "Busy bee"],
    ["snail", "Slow and steady"],
    ["can", "Water the plants"],
  ]),
  pack("makers", "Maker night", [
    ["bulb", "Bright idea"],
    ["gear", "Fix it together"],
    ["robot", "Beep boop"],
    ["rocket", "Ship it"],
    ["solder", "Hot glue time"],
    ["heart-bolt", "Made with love"],
  ]),
];
