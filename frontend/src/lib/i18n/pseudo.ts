/**
 * Pseudo-locales for layout checks (docs/i18n.md): `?lang=en-XA` shows every English message
 * accented and about 40 % longer in [brackets], so truncation and hard-coded text stand out;
 * `?lang=ar-XB` does the same right to left. Plurals and tags work as in English.
 */
export const PSEUDO_LOCALES = ["en-XA", "ar-XB"];

const ACCENTS: Record<string, string> = {
  a: "á", b: "ƀ", c: "ç", d: "ð", e: "é", f: "ƒ", g: "ĝ", h: "ĥ", i: "í", j: "ĵ", k: "ķ", l: "ļ", m: "ɱ",
  n: "ñ", o: "ó", p: "þ", q: "ǫ", r: "ŕ", s: "š", t: "ţ", u: "ú", v: "ṽ", w: "ŵ", x: "ẋ", y: "ý", z: "ž",
  A: "Á", B: "Ɓ", C: "Ç", D: "Ð", E: "É", F: "Ƒ", G: "Ĝ", H: "Ĥ", I: "Í", J: "Ĵ", K: "Ķ", L: "Ļ", M: "Ṁ",
  N: "Ñ", O: "Ó", P: "Þ", Q: "Ǫ", R: "Ŕ", S: "Š", T: "Ţ", U: "Ú", V: "Ṽ", W: "Ŵ", X: "Ẋ", Y: "Ý", Z: "Ž",
};

/** Accents and lengthens formatted UI text (applied after placeholders are filled in). */
export function pseudoText(text: string, locale: string): string {
  let letters = 0;
  const out = [...text].map((ch) => {
    if (/\p{L}/u.test(ch)) letters++;
    return ACCENTS[ch] ?? ch;
  }).join("");
  const padding = "~".repeat(Math.ceil(letters * 0.4));
  const result = `[${out}${padding ? ` ${padding}` : ""}]`;
  return locale === "ar-XB" ? `\u202e${result}\u202c` : result;
}
