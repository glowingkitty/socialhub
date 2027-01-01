/**
 * The drawings people in Lockdown mode have instead of a picture (docs/specs/drawn-pictures.md):
 * fifty animals and things, and people put together from parts. `drawings.json` is the only
 * definition of the art; this file and the Apple app (SocialHubKit `DrawnPicture`) turn it into
 * the same shapes. A choice is a few small words, never an image: it travels sealed inside the
 * private profile (`socialhub_client_core::drawn_picture`).
 */
import { sha256 } from "../generated-avatar";
import { t, type PlainMessageKey } from "#lib/i18n";
import { formatList } from "#lib/i18n/format";
import data from "./drawings.json" with { type: "json" };

export interface Shape {
  d?: string;
  circle?: number[];
  ellipse?: number[];
  /** x, y, width, height, corner radius */
  rect?: number[];
  /** A colour, or a part's colour: @skin, @hair, @cloth, @wrap, @frame, @brow, @light. */
  fill?: string;
  fillOpacity?: number;
  stroke?: string;
  width?: number;
  round?: boolean;
  evenOdd?: boolean;
  opacity?: number;
  /** degrees, centre x, centre y */
  turn?: number[];
}
interface Style { back: Shape[]; front: Shape[]; under?: Shape[]; drape?: Shape[]; ears?: boolean }
interface Thing { id: string; pattern: string; backgrounds: string[]; shapes: Shape[] }
interface Drawings {
  size: number;
  colours: { background: Record<string, { plain: string; deep: string; light: string }>; skin: Record<string, string>; hair: Record<string, string> };
  patterns: Record<string, Shape[]>;
  things: { place: number[]; all: Thing[] };
  people: {
    place: number[]; noHair: string; lightBrow: { hair: string[]; colour: string };
    styles: Record<string, Style>; wear: Record<string, Shape[]>; extras: Record<string, Shape[]>; base: Record<string, Shape[]>;
    order: string[]; pattern: string; rows: { style: string[]; hair: string[]; skin: string[]; extras: string[]; background: string[] };
    all: (DrawnPerson & { id: string })[];
  };
}
export const DRAWINGS = data as unknown as Drawings;

export interface DrawnPerson {
  style: string;
  /** Missing: no hair (a beard is then dark). */
  hair?: string;
  skin: string;
  background: string;
  wear: string;
  cloth: string;
  wrap: string;
  frame: string;
  extras: string[];
}
/** What someone chose: an animal or a thing, or a person. */
export type DrawnPicture = { thing: string; background: string } | { person: DrawnPerson };

const things = new Map(DRAWINGS.things.all.map((thing) => [thing.id, thing]));
const has = (table: object, key: unknown): key is string => typeof key === "string" && Object.hasOwn(table, key);
const isHex = (value: unknown): value is string => typeof value === "string" && /^#[0-9a-f]{6}$/.test(value);

/** A received choice, or null when this version can't draw it (the automatic picture shows instead). */
export function drawnPictureOf(value: unknown): DrawnPicture | null {
  if (!value || typeof value !== "object") return null;
  const { thing, background, person } = value as { thing?: unknown; background?: unknown; person?: Partial<DrawnPerson> };
  const { people, colours } = DRAWINGS;
  if (typeof thing === "string") return things.has(thing) && has(colours.background, background) ? { thing, background } : null;
  if (!person || typeof person !== "object") return null;
  const { style, hair, skin, wear, cloth, wrap, frame, extras } = person;
  if (!has(people.styles, style) || !has(colours.skin, skin) || !has(colours.background, person.background) || !has(people.wear, wear)) return null;
  if (!isHex(cloth) || !isHex(wrap) || !isHex(frame) || (hair !== undefined && !has(colours.hair, hair))) return null;
  if (!Array.isArray(extras) || !extras.every((extra) => has(people.extras, extra))) return null;
  return { person: { style, ...(hair === undefined ? {} : { hair }), skin, background: person.background, wear, cloth, wrap, frame, extras: [...new Set(extras)] } };
}

/** The ready-made people and things as choices. */
export const THING_CHOICES: DrawnPicture[] = DRAWINGS.things.all.map((thing) => ({ thing: thing.id, background: thing.backgrounds[0] }));
export const PEOPLE_CHOICES: DrawnPicture[] = DRAWINGS.people.all.map(({ id: _id, ...person }) => ({ person }));

export const backgroundOf = (picture: DrawnPicture) => DRAWINGS.colours.background["person" in picture ? picture.person.background : picture.background];

// ---- shapes → SVG ----
const escape = (value: string | number) => String(value).replace(/[&"<]/g, (c) => `&#${c.charCodeAt(0)};`);
function shapeSvg(shape: Shape, colours: Record<string, string>): string {
  const colour = (value: string) => escape(colours[value] ?? value);
  let rest = shape.fill ? ` fill="${colour(shape.fill)}"` : ' fill="none"';
  if (shape.fillOpacity !== undefined) rest += ` fill-opacity="${shape.fillOpacity}"`;
  if (shape.stroke) rest += ` stroke="${colour(shape.stroke)}" stroke-width="${shape.width}"`;
  if (shape.round) rest += ' stroke-linecap="round" stroke-linejoin="round"';
  if (shape.opacity !== undefined) rest += ` opacity="${shape.opacity}"`;
  if (shape.evenOdd) rest += ' fill-rule="evenodd"';
  if (shape.turn) rest += ` transform="rotate(${shape.turn.join(" ")})"`;
  if (shape.d) return `<path d="${escape(shape.d)}"${rest}/>`;
  if (shape.circle) return `<circle cx="${shape.circle[0]}" cy="${shape.circle[1]}" r="${shape.circle[2]}"${rest}/>`;
  if (shape.ellipse) return `<ellipse cx="${shape.ellipse[0]}" cy="${shape.ellipse[1]}" rx="${shape.ellipse[2]}" ry="${shape.ellipse[3]}"${rest}/>`;
  const [x, y, width, height, rx] = shape.rect!;
  return `<rect x="${x}" y="${y}" width="${width}" height="${height}" rx="${rx}"${rest}/>`;
}

/** The layers of a person, back to front. */
export function personShapes(person: DrawnPerson): Shape[] {
  const { styles, wear, extras, base, order } = DRAWINGS.people;
  const style = styles[person.style];
  const on = (extra: string) => person.extras.includes(extra);
  return order.flatMap((layer): Shape[] => {
    switch (layer) {
      case "back": return style.back;
      case "front": return style.front;
      case "drape": return style.drape ?? [];
      case "under": return person.hair && !on("beard") ? style.under ?? [] : [];
      case "wear": return wear[person.wear];
      case "ears": return style.ears === false ? [] : base.ears;
      case "mouth": return on("beard") ? [] : base[on("moustache") ? "smallMouth" : "mouth"];
      default: return Object.hasOwn(extras, layer) ? (on(layer) ? extras[layer] : []) : base[layer];
    }
  });
}
export function personColours(person: DrawnPerson): Record<string, string> {
  const { noHair, lightBrow } = DRAWINGS.people;
  const hair = person.hair ? DRAWINGS.colours.hair[person.hair] : noHair;
  return {
    "@skin": DRAWINGS.colours.skin[person.skin], "@hair": hair, "@cloth": person.cloth, "@wrap": person.wrap, "@frame": person.frame,
    "@brow": person.hair && lightBrow.hair.includes(person.hair) ? lightBrow.colour : hair,
  };
}

export function drawnPictureSvg(picture: DrawnPicture): string {
  const person = "person" in picture ? picture.person : null;
  const shapes = person ? personShapes(person) : things.get((picture as { thing: string }).thing)!.shapes;
  const [x, y, sx, sy] = (person ? DRAWINGS.people : DRAWINGS.things).place;
  const colours = person ? personColours(person) : {};
  return `<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="0 0 100 100"><rect width="100" height="100" fill="${backgroundOf(picture).plain}"/><g transform="translate(${x} ${y}) scale(${sx} ${sy})">${shapes.map((shape) => shapeSvg(shape, colours)).join("")}</g></svg>`;
}

const cache = new Map<string, string>();
const DOMAIN = new TextEncoder().encode("socialhub/generated-avatar/v2\0");
/** The automatic drawing of somebody without a picture, from the public identity key (same rule as the Rust core and Apple). */
export function automaticPicture(key: Uint8Array): DrawnPicture {
  const input = new Uint8Array(DOMAIN.length + key.length);
  input.set(DOMAIN);
  input.set(key, DOMAIN.length);
  const list = DRAWINGS.things.all;
  const first = new DataView(sha256(input).buffer).getUint32(0, true) % (list.length * 5);
  const thing = list[first % list.length];
  return { thing: thing.id, background: thing.backgrounds[Math.floor(first / list.length)] };
}

/** The drawing as an image address, for everywhere a picture is shown. */
export function drawnPictureSrc(picture: DrawnPicture): string {
  const key = JSON.stringify(picture);
  let src = cache.get(key);
  if (!src) {
    if (cache.size > 400) cache.clear();
    cache.set(key, (src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(drawnPictureSvg(picture))}`));
  }
  return src;
}

/** The patterned band behind the picture, `width` × `height` px. */
export function drawnBannerSvg(picture: DrawnPicture, width: number, height: number): string {
  const colours = backgroundOf(picture);
  const pattern = "person" in picture ? DRAWINGS.people.pattern : things.get(picture.thing)!.pattern;
  const tile = DRAWINGS.patterns[pattern].map((shape) => shapeSvg(shape, { "@light": colours.light })).join("");
  // People have a grid of dots, the animals and things bigger motifs.
  const dots = pattern === DRAWINGS.people.pattern;
  const [stepX, stepY, startX, startY, shift] = dots ? [52, 44, 0, 22, 26] : [88, 62, -10, 26, 44];
  let marks = "";
  for (let row = 0; startY + row * stepY < height + 40; row++)
    for (let column = 0; startX + column * stepX < width + 60; column++) {
      const x = startX + column * stepX + (row % 2 ? shift : 0), y = startY + row * stepY;
      const third = dots ? (((column - row) % 3) + 3) % 3 === 2 : (column + Math.ceil(row / 2)) % 3 === 2;
      marks += `<g transform="translate(${x} ${y}) scale(${dots ? (third ? 5 / 9 : 1) : third ? 1 : 0.8})">${tile}</g>`;
    }
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}"><rect width="${width}" height="${height}" fill="${colours.deep}"/>${marks}</svg>`;
}
export const drawnBannerSrc = (picture: DrawnPicture, width: number, height: number) => `data:image/svg+xml;charset=utf-8,${encodeURIComponent(drawnBannerSvg(picture, width, height))}`;

// ---- words ----
const word = (group: string, id: string) => t(`drawings.${group}${id[0].toUpperCase()}${id.slice(1)}` as PlainMessageKey);
export const styleName = (style: string) => word("style", style);
export const extraName = (extra: string) => word("extra", extra);
export const hairName = (hair: string) => word("hair", hair);
export const backgroundName = (background: string) => word("background", background);

/** What a screen reader says: "An owl at night", "Person with curls and glasses, hair colour: red". */
export function drawnPictureName(picture: DrawnPicture): string {
  if (!("person" in picture)) return word("thing", picture.thing);
  const { style, hair, extras } = picture.person;
  const features = formatList([styleName(style), ...DRAWINGS.people.rows.extras.filter((extra) => extras.includes(extra)).map(extraName)]);
  return hair && !["scarf", "turban", "bald"].includes(style) ? t("drawings.personHair", { features, colour: hairName(hair) }) : t("drawings.person", { features });
}
/** The heading once it is chosen ("You're the owl") and the button ("Use the owl"). */
export const chosenTitle = (picture: DrawnPicture) => "person" in picture ? t("drawings.personChosen") : word("chosen", picture.thing);
export const useLabel = (picture: DrawnPicture) => "person" in picture ? t("drawings.useThis") : word("use", picture.thing);

/** A new order of `list` (Fisher–Yates), so nobody is offered the same four first. */
export function shuffled<T>(list: readonly T[], random: () => number = Math.random): T[] {
  const out = [...list];
  for (let i = out.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}
/** Page `page` of four, going round; the last page fills up from the start so there are always four. */
export const fourOf = <T,>(list: readonly T[], page: number): T[] => Array.from({ length: 4 }, (_, i) => list[(page * 4 + i) % list.length]);
