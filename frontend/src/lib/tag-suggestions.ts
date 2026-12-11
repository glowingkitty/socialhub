import { catalog, fold } from "./interests";

export const TAG_LIMIT = 5;
type Language = "en" | "de" | "es" | "fr";
export type TagAliases = Record<string, string[]>;
type Dictionary = TagAliases;

function fromRows(rows: string[][]): Dictionary {
  return Object.fromEntries(catalog.interests.flatMap(({ id }, index) => rows[index]?.length ? [[id, rows[index]]] : []));
}

const dictionaries = {
  de: () => import("./interests/de.json", { with: { type: "json" } }).then(({ default: rows }) => fromRows(rows)),
  es: () => import("./interests/es.json", { with: { type: "json" } }).then(({ default: rows }) => fromRows(rows)),
  fr: () => import("./interests/fr.json", { with: { type: "json" } }).then(({ default: rows }) => fromRows(rows)),
};

// A future on-device Gist adapter can supply candidate IDs here. The dictionary, ranking,
// selection limit and user's removals apply equally to both sources.
export type LocalTagCandidates = (title: string, description: string) => readonly string[];

const supported = new Set(["en", "de", "es", "fr"]);
const active = new Set(catalog.interests.filter(({ retired }) => !retired).map(({ id }) => id));
const cache = new Map<Language, Promise<Dictionary>>();

function languages(preferences: readonly string[]): Language[] {
  const values = preferences.map((value) => value.toLowerCase().split("-")[0]).filter((value) => supported.has(value));
  return values.length ? [...new Set(values)] as Language[] : ["en"];
}

function dictionary(language: Language): Promise<Dictionary> {
  const saved = cache.get(language);
  if (saved) return saved;
  const data = language === "en"
    ? Promise.resolve(Object.fromEntries(catalog.interests.filter(({ retired }) => !retired)
      .map(({ id, label, synonyms }) => [id, [label.en, ...(synonyms.en ?? [])]])))
    : dictionaries[language]();
  cache.set(language, data);
  void data.catch(() => cache.delete(language));
  return data;
}

export async function loadTagAliases(preferences: readonly string[]): Promise<TagAliases> {
  const sources = await Promise.all(languages(preferences).filter((language) => language !== "en").map(dictionary));
  return Object.fromEntries(catalog.interests.flatMap(({ id }) => {
    const aliases = [...new Set(sources.flatMap((source) => source[id] ?? []))];
    return aliases.length ? [[id, aliases]] : [];
  }));
}

export function exactTagAlias(raw: string, aliases: TagAliases) {
  const key = fold(raw);
  if (!key) return undefined;
  return Object.keys(aliases).sort().find((id) => aliases[id].some((alias) => fold(alias) === key));
}

const endings: Record<Language, string[]> = {
  en: ["ies", "ing", "es", "s"],
  de: ["ern", "en", "er", "es", "e", "n", "s"],
  es: ["es", "s"],
  fr: ["aux", "eux", "s", "x"],
};
const words = (value: string) => fold(value).match(/[\p{L}\p{N}]+/gu) ?? [];
function stems(word: string, language: Language) {
  const values = [word];
  for (const ending of endings[language]) {
    if (!word.endsWith(ending)) continue;
    const suffix = ending === "ies" ? "y" : ending === "aux" ? "al" : ending === "eux" ? "eu" : "";
    const base = word.slice(0, -ending.length) + suffix;
    if (base.length >= 4) values.push(base);
  }
  return values;
}
function contains(tokens: string[][], phrase: string[][]) {
  return tokens.some((_, offset) => offset + phrase.length <= tokens.length && phrase.every((word, i) =>
    word.some((stem) => tokens[offset + i].includes(stem))));
}

export async function loadTagMatcher(preferences: readonly string[], localCandidates?: LocalTagCandidates) {
  const locales = languages(preferences);
  const compiled = (await Promise.all(locales.map(async (locale) => {
    const data = await dictionary(locale);
    return Object.entries(data).flatMap(([id, names]) =>
      active.has(id) ? names.map((name) => ({ id, phrase: words(name).map((word) => stems(word, locale)), locale })).filter(({ phrase }) => phrase.length) : []);
  }))).flat();

  return (title: string, description: string, excluded: ReadonlySet<string> = new Set()) => {
    const tokens = new Map(locales.map((locale) => [locale, {
      heading: words(title).map((word) => stems(word, locale)),
      body: words(description).map((word) => stems(word, locale)),
    }]));
    const scores = new Map<string, number>();
    for (const id of localCandidates?.(title, description) ?? []) if (active.has(id)) scores.set(id, 1);
    for (const { id, phrase, locale } of compiled) {
      const { heading, body } = tokens.get(locale)!;
      const weight = contains(heading, phrase) ? 100 : contains(body, phrase) ? 10 : 0;
      if (weight) scores.set(id, Math.max(scores.get(id) ?? 0, weight + Math.min(phrase.length, 9)));
    }
    return [...scores].filter(([id]) => !excluded.has(id))
      .sort(([a, x], [b, y]) => y - x || (a < b ? -1 : a > b ? 1 : 0))
      .slice(0, TAG_LIMIT).map(([id]) => id);
  };
}
