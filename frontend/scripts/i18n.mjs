#!/usr/bin/env node
/**
 * SocialHub UI strings: one ICU MessageFormat catalog for web, Apple and the server
 * (docs/i18n.md).
 *
 *   node scripts/i18n.mjs build          validate the catalog and write the generated files
 *   node scripts/i18n.mjs check          validate, fail on stale generated files and on hard-coded UI strings
 *   node scripts/i18n.mjs lint [--report] [paths…]   only the hard-coded string scan (--report: counts per file)
 *
 *   node scripts/i18n.mjs report         missing translations per language and keys no code uses
 *   node scripts/i18n.mjs extract <file> suggested catalog entries for a file's hard-coded strings
 *
 * Source:     frontend/src/lib/i18n/messages/<lang>/<namespace>.json   (flat JSON, ICU; one folder per language)
 *             frontend/src/lib/i18n/context/<namespace>.json         (translator notes, optional)
 *             frontend/src/lib/i18n/fallback.json                    (languages allowed to miss keys: English fills in)
 * Generated:  frontend/src/lib/i18n/keys.generated.ts            (TypeScript key and parameter types)
 *             frontend/src/lib/i18n/manifest.generated.ts      (languages, names, direction, partial namespaces)
 *             apple/SocialHub/Resources/Localization/Localizable.xcstrings   (String Catalog, plurals)
 *             apple/SocialHubKit/Sources/SocialHubKit/L10n/Strings.generated.swift (typed Swift accessors)
 * The server reads the `server` namespace directly (crates/socialhub-server/src/i18n.rs).
 */
import { readFileSync, writeFileSync, readdirSync, existsSync, mkdirSync, statSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { parse, TYPE } from "@formatjs/icu-messageformat-parser";

const here = dirname(fileURLToPath(import.meta.url));
const frontend = resolve(here, "..");
const root = resolve(frontend, "..");
const i18nDir = join(frontend, "src/lib/i18n");
const messagesDir = join(i18nDir, "messages");
const OUT_TS = join(i18nDir, "keys.generated.ts");
const OUT_XCSTRINGS = join(root, "apple/SocialHub/Resources/Localization/Localizable.xcstrings");
const OUT_SWIFT = join(root, "apple/SocialHubKit/Sources/SocialHubKit/L10n/Strings.generated.swift");
const OUT_MANIFEST = join(i18nDir, "manifest.generated.ts");
const SOURCE = "en";
/** Namespaces the Rust server renders: plain `{arg}` placeholders only (no plurals, no tags). */
const SERVER_NAMESPACES = new Set(["server", "email", "pwa"]);
/** Namespaces only the server uses: not in the Apple String Catalog. */
const NOT_APPLE = new Set(["server", "email", "pwa"]);
const RTL = new Set(["ar", "fa", "he", "ur", "ps", "sd", "ug", "yi", "dv", "ckb"]);
const PLURAL_CATEGORIES = new Set(["zero", "one", "two", "few", "many", "other", "=0"]);

/** One folder per language; English first. Adding a language = adding a folder (docs/i18n.md). */
const LANGS = readdirSync(messagesDir).filter((d) => /^[a-z]{2,3}(-[A-Z][a-z]{3})?(-[A-Z]{2})?$/.test(d) && statSync(join(messagesDir, d)).isDirectory())
  .sort((a, b) => (a === SOURCE ? -1 : b === SOURCE ? 1 : a.localeCompare(b)));
const FALLBACK = new Set(existsSync(join(i18nDir, "fallback.json")) ? JSON.parse(readFileSync(join(i18nDir, "fallback.json"), "utf8")) : []);
const endonym = (code) => { const n = new Intl.DisplayNames([code], { type: "language" }).of(code) ?? code; return n.charAt(0).toLocaleUpperCase(code) + n.slice(1); };
const languages = LANGS.map((code) => ({ code, name: endonym(code), dir: RTL.has(code.split("-")[0]) ? "rtl" : "ltr" }));

const errors = [];
const missingNotes = [];
const missing = (message) => missingNotes.push(message);
const warnings = [];
const fail = (message) => errors.push(message);

// ---------------------------------------------------------------- catalog
function loadCatalog() {
  /** catalog[lang][fullKey] = message; comments[fullKey] = translator note (from the English file). */
  const catalog = Object.fromEntries(LANGS.map((l) => [l, {}]));
  const comments = {};
  const namespaces = {};
  for (const lang of LANGS) {
    const dir = join(messagesDir, lang);
    if (!existsSync(dir)) { fail(`missing folder messages/${lang}`); continue; }
    namespaces[lang] = readdirSync(dir).filter((f) => f.endsWith(".json")).map((f) => f.slice(0, -5)).sort();
    for (const ns of namespaces[lang]) {
      if (!/^[a-z][a-zA-Z0-9]*$/.test(ns)) fail(`messages/${lang}/${ns}.json: namespace must be camelCase letters`);
      let data;
      try { data = JSON.parse(readFileSync(join(dir, `${ns}.json`), "utf8")); }
      catch (e) { fail(`messages/${lang}/${ns}.json: ${e.message}`); continue; }
      for (const [key, value] of Object.entries(data)) {
        if (!/^[a-z][a-zA-Z0-9]*$/.test(key)) fail(`messages/${lang}/${ns}.json: key "${key}" must be camelCase (letters and digits)`);
        if (typeof value !== "string" || !value.trim()) { fail(`messages/${lang}/${ns}.json: "${key}" must be a non-empty string`); continue; }
        catalog[lang][`${ns}.${key}`] = value;
      }
    }
  }
  for (const ns of namespaces[SOURCE] ?? []) {
    const path = join(i18nDir, "context", `${ns}.json`);
    if (existsSync(path)) for (const [key, note] of Object.entries(JSON.parse(readFileSync(path, "utf8")))) comments[`${ns}.${key}`] = String(note);
  }
  const sourceNs = namespaces[SOURCE] ?? [];
  for (const lang of LANGS) {
    if (lang === SOURCE) continue;
    const partial = FALLBACK.has(lang);
    for (const ns of sourceNs) if (!namespaces[lang]?.includes(ns) && !partial) fail(`messages/${lang}/${ns}.json is missing`);
    for (const ns of namespaces[lang] ?? []) if (!sourceNs.includes(ns)) fail(`messages/${lang}/${ns}.json has no English source`);
    for (const key of Object.keys(catalog[SOURCE])) if (!(key in catalog[lang])) (partial ? missing : fail)(`${lang}: untranslated ${key}`);
    for (const key of Object.keys(catalog[lang])) if (!(key in catalog[SOURCE])) fail(`${lang}: ${key} is not in English`);
  }
  return { catalog, comments };
}

/** Arguments a message uses, in order of first appearance: name → "string" | "number"; plus tags. */
function signature(ast, out = { args: new Map(), tags: new Set(), plural: null }) {
  for (const el of ast) {
    switch (el.type) {
      case TYPE.argument: if (!out.args.has(el.value)) out.args.set(el.value, "string"); break;
      case TYPE.number: out.args.set(el.value, "number"); break;
      case TYPE.plural:
        out.args.set(el.value, "number");
        for (const option of Object.values(el.options)) signature(option.value, out);
        break;
      case TYPE.select:
        if (!out.args.has(el.value)) out.args.set(el.value, "string");
        for (const option of Object.values(el.options)) signature(option.value, out);
        break;
      case TYPE.tag: out.tags.add(el.value); signature(el.children, out); break;
      case TYPE.date: case TYPE.time:
        out.unsupported = "date/time arguments: format with i18n/format and pass a string"; break;
      default: break;
    }
  }
  return out;
}

function validate({ catalog }) {
  const parsed = Object.fromEntries(LANGS.map((l) => [l, {}]));
  for (const lang of LANGS) {
    for (const [key, message] of Object.entries(catalog[lang])) {
      let ast;
      try { ast = parse(message, { requiresOtherClause: true, shouldParseSkeletons: false }); }
      catch (e) { fail(`${lang} ${key}: ICU syntax: ${e.message}`); continue; }
      parsed[lang][key] = ast;
      const sig = signature(ast);
      if (sig.unsupported) fail(`${lang} ${key}: ${sig.unsupported}`);
      const plurals = ast.filter((el) => el.type === TYPE.plural);
      const nested = JSON.stringify(ast.filter((el) => el.type !== TYPE.plural)).includes(`"type":${TYPE.plural}`);
      if (nested || plurals.length > 1 || (plurals.length === 1 && ast.some((el) => el.type !== TYPE.plural && !(el.type === TYPE.literal && !el.value.trim()))))
        fail(`${lang} ${key}: a plural must be the whole message (write the full sentence in each branch)`);
      for (const el of plurals) {
        for (const category of Object.keys(el.options))
          if (!PLURAL_CATEGORIES.has(category)) fail(`${lang} ${key}: plural branch "${category}" is not supported (use zero/one/two/few/many/other or =0)`);
        if (el.offset) fail(`${lang} ${key}: plural offset is not supported`);
      }
      if (ast.some((el) => el.type === TYPE.select)) fail(`${lang} ${key}: select is not supported; use separate keys`);
      const ns = key.split(".")[0];
      if (SERVER_NAMESPACES.has(ns) && ast.some((el) => el.type !== TYPE.literal && el.type !== TYPE.argument))
        fail(`${lang} ${key}: server messages take plain {arg} placeholders only`);
      if (/[^\s]'[^\s]/.test(message.replace(/''/g, "")) && /'[{}#]/.test(message)) fail(`${lang} ${key}: an apostrophe before { } or # starts ICU quoting; use ’`);
    }
  }
  for (const [key, ast] of Object.entries(parsed[SOURCE])) {
    const base = signature(ast);
    for (const lang of LANGS) {
      if (lang === SOURCE || !parsed[lang][key]) continue;
      const other = signature(parsed[lang][key]);
      const a = [...base.args].map(([n, k]) => `${n}:${k}`).sort().join(",");
      const b = [...other.args].map(([n, k]) => `${n}:${k}`).sort().join(",");
      if (a !== b) fail(`${lang} ${key}: placeholders {${b}} differ from English {${a}}`);
      if ([...base.tags].sort().join() !== [...other.tags].sort().join()) fail(`${lang} ${key}: tags differ from English`);
      if (catalog[lang][key] === catalog[SOURCE][key] && /\p{L}{4,}/u.test(catalog[SOURCE][key]) && !/^\{/.test(catalog[SOURCE][key]))
        warnings.push(`${lang} ${key}: same as English ("${catalog[SOURCE][key].slice(0, 40)}")`);
    }
  }
  return parsed;
}

// ---------------------------------------------------------------- TypeScript
function generateTs({ catalog }, parsed) {
  const lines = [
    "// Generated by frontend/scripts/i18n.mjs from frontend/src/lib/i18n/messages. Do not edit.",
    "/* eslint-disable */",
    "",
    "/** Every message key and the values its placeholders take (`undefined`: none). */",
    "export interface MessageParams {",
  ];
  for (const key of Object.keys(catalog[SOURCE]).sort()) {
    const sig = signature(parsed[SOURCE][key]);
    const args = [...sig.args].map(([n, k]) => `${JSON.stringify(n)}: ${k === "number" ? "number" : "string | number"}`);
    const tags = [...sig.tags].map((t) => `${JSON.stringify(t)}: RichTag`);
    const all = [...args, ...tags];
    lines.push(`  ${JSON.stringify(key)}: ${all.length ? `{ ${all.join("; ")} }` : "undefined"};`);
  }
  lines.push("}", "", "export type MessageKey = keyof MessageParams;",
    "export type PlainMessageKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];",
    "/** Renders a rich-text tag's children, e.g. `<link>terms</link>`. */",
    "export type RichTag = (chunks: import(\"react\").ReactNode[]) => import(\"react\").ReactNode;", "");
  return lines.join("\n");
}

// ---------------------------------------------------------------- manifest
/** Small and bundled with the app shell: never message text, only which files exist. */
function generateManifest({ catalog }) {
  const namespaces = [...new Set(Object.keys(catalog[SOURCE]).map((k) => k.split(".")[0]))].sort();
  const missingNs = {};
  for (const lang of LANGS) {
    if (lang === SOURCE) continue;
    const ns = namespaces.filter((n) => Object.keys(catalog[SOURCE]).some((k) => k.startsWith(`${n}.`) && !(k in catalog[lang])));
    if (ns.length) missingNs[lang] = ns;
  }
  const manifest = { languages: languages.map((l) => ({ ...l, partial: Boolean(missingNs[l.code]) })), missing: missingNs };
  return "// Generated by frontend/scripts/i18n.mjs. Do not edit.\nexport default " + JSON.stringify(manifest, null, 2) + ";\n";
}

// ---------------------------------------------------------------- report and extract
function report({ catalog, comments }) {
  const keys = Object.keys(catalog[SOURCE]);
  for (const lang of LANGS.slice(1)) {
    const absent = keys.filter((k) => !(k in catalog[lang]));
    console.log(`${lang}: ${keys.length - absent.length}/${keys.length} translated${FALLBACK.has(lang) ? " (fallback language)" : ""}`);
    for (const k of absent.slice(0, 50)) console.log(`  missing ${k}`);
  }
  const files = [
    ...walk(join(frontend, "src"), (p) => /\.(tsx?)$/.test(p) && !/generated/.test(p)),
    ...walk(join(root, "apple"), (p) => p.endsWith(".swift") && !/generated/.test(p)),
    ...walk(join(root, "crates/socialhub-server/src"), (p) => p.endsWith(".rs")),
    ...walk(join(frontend, "static"), (p) => p.endsWith(".js")),
  ];
  const text = files.map((f) => readFileSync(f, "utf8")).join("\n");
  const swiftName = (key) => { const [ns, name] = key.split("."); return `L10n.${ns[0].toUpperCase()}${ns.slice(1)}.${name}`; };
  const unused = keys.filter((k) => !text.includes(`"${k}"`) && !text.includes(`'${k}'`) && !text.includes(swiftName(k)) && !/^dynamic\b/i.test(comments[k] ?? ""));
  console.log(`unused: ${unused.length} key(s) (a context note starting with "dynamic" marks keys built at run time)`);
  for (const k of unused) console.log(`  unused ${k}`);
}

const camel = (text) => text.normalize("NFKD").replace(/[^\p{L}\p{N}\s]/gu, " ").trim().split(/\s+/).slice(0, 5)
  .map((w, i) => (i ? w[0].toUpperCase() + w.slice(1).toLowerCase() : w.toLowerCase())).join("") || "text";
async function extract(paths) {
  const ignore = existsSync(ignoreFile) ? JSON.parse(readFileSync(ignoreFile, "utf8")) : {};
  const { web, swift } = lintTargets(paths);
  const findings = [...(await lintWeb(web, ignore)), ...lintSwift(swift, ignore)];
  const entries = {};
  for (const f of findings) {
    const m = f.what.match(/"((?:[^"\\]|\\.)*)"/) ?? f.what.match(/`([^`]*)`/) ?? f.what.match(/: (.+)$/);
    const raw = (m?.[1] ?? "").trim().replace(/\$\{([^}]*)\}/g, (_, e) => `{${camel(e)}}`).replace(/\\\(([^)]*)\)/g, (_, e) => `{${camel(e)}}`);
    entries[camel(raw)] = raw;
    console.error(`${f.file}:${f.line}  →  ${camel(raw)}`);
  }
  console.log(JSON.stringify(entries, null, 2));
}

// ---------------------------------------------------------------- Apple
const swiftReserved = new Set(["associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init", "inout", "internal", "let", "open", "operator", "private", "protocol", "public", "rethrows", "static", "struct", "subscript", "typealias", "var", "break", "case", "continue", "default", "defer", "do", "else", "fallthrough", "for", "guard", "if", "in", "repeat", "return", "switch", "where", "while", "as", "catch", "false", "is", "nil", "super", "self", "Self", "throw", "throws", "true", "try", "Type", "some", "any"]);
const swiftId = (name) => (swiftReserved.has(name) ? `\`${name}\`` : name);
const swiftString = (s) => `"${s.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n").replace(/\t/g, "\\t")}"`;

/** An ICU element list as a printf format with positional arguments (`%1$@`, `%2$lld`). */
function toFormat(ast, order, kinds, hasArgs, pound = null) {
  let out = "";
  for (const el of ast) {
    switch (el.type) {
      case TYPE.literal: out += hasArgs ? el.value.replace(/%/g, "%%") : el.value; break;
      case TYPE.argument: out += `%${order.indexOf(el.value) + 1}$${kinds.get(el.value) === "number" ? "lld" : "@"}`; break;
      case TYPE.number: out += `%${order.indexOf(el.value) + 1}$lld`; break;
      case TYPE.pound: out += pound ? `%${order.indexOf(pound) + 1}$lld` : "#"; break;
      case TYPE.tag: out += `<${el.value}>${toFormat(el.children, order, kinds, hasArgs, pound)}</${el.value}>`; break;
      default: throw new Error(`unsupported element ${el.type}`);
    }
  }
  return out;
}

/** {plural?: {arg, forms: {category: format}}, format?: string} for one message in one language. */
function appleForm(ast, order, kinds) {
  const hasArgs = order.length > 0;
  const plural = ast.find((el) => el.type === TYPE.plural);
  if (!plural) return { format: toFormat(ast, order, kinds, hasArgs) };
  const forms = {};
  for (const [category, option] of Object.entries(plural.options))
    forms[category === "=0" ? "zero" : category] = toFormat(option.value, order, kinds, true, plural.value);
  return { plural: { arg: plural.value, forms } };
}

function generateApple({ catalog, comments }, parsed) {
  const strings = {};
  const swift = new Map(); // namespace → lines
  for (const key of Object.keys(catalog[SOURCE]).sort()) {
    if (NOT_APPLE.has(key.split(".")[0])) continue;
    const sig = signature(parsed[SOURCE][key]);
    const order = [...sig.args.keys()];
    const kinds = sig.args;
    const entry = { extractionState: "manual", localizations: {} };
    if (comments[key]) entry.comment = comments[key];
    let english;
    for (const lang of LANGS) {
      if (!parsed[lang][key]) continue; // a fallback language: the catalog's source language fills in
      const form = appleForm(parsed[lang][key], order, kinds);
      if (lang === SOURCE) english = form;
      const unit = (value) => ({ stringUnit: { state: "translated", value } });
      // Xcode's direct plural variations need a numeric format in at least one branch.
      // An explicit substitution retains the selector when the written forms omit the count.
      if (!form.plural) entry.localizations[lang] = unit(form.format);
      else if (order.length === 1 && Object.values(form.plural.forms).some((value) => value.includes("%1$lld"))) {
        entry.localizations[lang] = { variations: { plural: Object.fromEntries(Object.entries(form.plural.forms).map(([c, v]) => [c, unit(v)])) } };
      } else {
        const argNum = order.indexOf(form.plural.arg) + 1;
        const own = new RegExp(`%${argNum}\\$lld`, "g");
        entry.localizations[lang] = {
          ...unit(`%#@${form.plural.arg}@`),
          substitutions: {
            [form.plural.arg]: {
              argNum, formatSpecifier: "lld",
              variations: { plural: Object.fromEntries(Object.entries(form.plural.forms).map(([c, v]) => [c, unit(v.replace(own, "%arg"))])) },
            },
          },
        };
      }
    }
    strings[key] = entry;

    const [ns, ...rest] = key.split(".");
    const name = rest.join(".");
    const lines = swift.get(ns) ?? [];
    const doc = catalog[SOURCE][key].replace(/\n/g, " ").replace(/\*\//g, "* /");
    lines.push(`        /// ${doc}`);
    const params = order.map((n) => `${n}: ${kinds.get(n) === "number" ? "Int" : "String"}`).join(", ");
    const args = order.map((n) => (kinds.get(n) === "number" ? `L10n.Arg.int(${swiftId(n)})` : `L10n.Arg.string(${swiftId(n)})`)).join(", ");
    if (!order.length) {
      lines.push(`        public static var ${swiftId(name)}: String { L10n.string(${swiftString(key)}, ${swiftString(english.format)}) }`);
    } else if (!english.plural) {
      lines.push(`        public static func ${swiftId(name)}(${params}) -> String { L10n.format(${swiftString(key)}, ${swiftString(english.format)}, [${args}]) }`);
    } else {
      const forms = Object.entries(english.plural.forms).map(([c, v]) => `${c}: ${swiftString(v)}`).join(", ");
      const countIndex = order.indexOf(english.plural.arg);
      lines.push(`        public static func ${swiftId(name)}(${params}) -> String { L10n.plural(${swiftString(key)}, count: ${swiftId(english.plural.arg)}, english: L10n.Forms(${forms}), [${args}], countIndex: ${countIndex}) }`);
    }
    swift.set(ns, lines);
  }
  const xcstrings = JSON.stringify({ sourceLanguage: SOURCE, strings, version: "1.0" }, null, 2) + "\n";
  const out = [
    "// Generated by frontend/scripts/i18n.mjs from frontend/src/lib/i18n/messages. Do not edit.",
    "// Keys are shared with the web app (`t(\"chats.emptyTitle\")` there is `L10n.Chats.emptyTitle` here).",
    "import Foundation",
    "",
    "extension L10n {",
    "    /// The app's languages: code and own name (one folder each in frontend/src/lib/i18n/messages).",
    `    public static let languages: [(code: String, name: String)] = [${languages.map((l) => `(${swiftString(l.code)}, ${swiftString(l.name)})`).join(", ")}]`,
    "    /// Right-to-left languages among them.",
    `    public static let rightToLeft: Set<String> = [${languages.filter((l) => l.dir === "rtl").map((l) => swiftString(l.code)).join(", ")}]`,
  ];
  for (const [ns, lines] of [...swift].sort(([a], [b]) => a.localeCompare(b))) {
    out.push("", `    public enum ${ns[0].toUpperCase()}${ns.slice(1)} {`, ...lines, "    }");
  }
  out.push("}", "");
  return { xcstrings, swift: out.join("\n") };
}

// ---------------------------------------------------------------- hard-coded string lint
const LETTER = /\p{L}/u;
/** A literal that reads as UI text: two letters and a space, or a capitalised word. */
const looksLikeText = (s) => LETTER.test(s) && (/\p{L}.*\s+.*\p{L}/su.test(s.trim()) || /^\s*[\p{Lu}]\p{Ll}/u.test(s)) && !/^[\w.-]+\/[\w./-]+$/.test(s) && !/^(https?:|mailto:|data:|#|\/)/.test(s.trim());
/** Stricter than looksLikeText for literals anywhere: a capitalised word followed by more words, or a sentence. */
const readsAsSentence = (s) => {
  if (s === null || !LETTER.test(s)) return false;
  const t = s.trim();
  if (/^[\w.:/#?=&%@+~-]*$/u.test(t)) return false; // ids, keys, paths, single words
  if (t.split(/\s+/).every((w) => /^[a-z0-9_:\-[\]=.#>*()!/@&|,]+$/.test(w))) return false; // class lists, selectors
  if (/[{};]/.test(t) && !/[.!?…]$/.test(t)) return false; // CSS, code
  return /^[\p{Lu}][\p{Ll}’']/u.test(t) || /\p{L}\s+\p{L}.*[.!?…:]$/u.test(t);
};
const USER_ATTRS =new Set(["aria-label", "aria-description", "aria-roledescription", "aria-valuetext", "aria-placeholder", "title", "placeholder", "alt", "label"]);
const USER_PROPS = new Set(["label", "title", "ariaLabel", "placeholder", "description", "message", "hint", "heading", "subtitle", "caption", "cta", "actionLabel", "confirmLabel", "cancelLabel", "emptyText", "emptyTitle", "emptyBody", "summary", "detail", "notice", "prompt", "tooltip", "buttonLabel", "explanation", "lead", "intro", "status", "error", "kicker"]);
const USER_CALLS = new Set(["toast", "showToast", "notify", "announce", "alert", "confirm", "prompt", "setError", "setNotice", "setStatus", "setMessage", "setHint", "flash", "showNotice"]);
const ignoreFile = join(i18nDir, "lint-ignore.json");

function ignoredLines(text) {
  const lines = text.split("\n");
  const set = new Set();
  lines.forEach((line, i) => { if (/i18n-ignore(?!-file)/.test(line)) { set.add(i + 1); set.add(i + 2); } });
  return { set, file: /i18n-ignore-file/.test(lines.slice(0, 15).join("\n")) };
}

function walk(dir, test, out = []) {
  if (!existsSync(dir)) return out;
  for (const name of readdirSync(dir)) {
    if (name === "node_modules" || name.startsWith(".")) continue;
    const path = join(dir, name);
    if (statSync(path).isDirectory()) walk(path, test, out);
    else if (test(path)) out.push(path);
  }
  return out;
}

async function lintWeb(files, ignore) {
  const ts = (await import("typescript")).default;
  const findings = [];
  for (const file of files) {
    const rel = relative(root, file);
    if (ignore[rel]) continue;
    const text = readFileSync(file, "utf8");
    const skip = ignoredLines(text);
    if (skip.file) continue;
    const source = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true, file.endsWith(".tsx") ? ts.ScriptKind.TSX : ts.ScriptKind.TS);
    const report = (node, what) => {
      const line = source.getLineAndCharacterOfPosition(node.getStart(source)).line + 1;
      if (skip.set.has(line)) return;
      if (findings.some((f) => f.file === rel && f.line === line)) return;
      findings.push({ file: rel, line, what: `${what}: ${node.getText(source).replace(/\s+/g, " ").slice(0, 80)}` });
    };
    const literalText = (node) => {
      if (!node) return null;
      if (ts.isStringLiteral(node) || ts.isNoSubstitutionTemplateLiteral(node)) return node.text;
      if (ts.isTemplateExpression(node)) return node.head.text + node.templateSpans.map((s) => " x " + s.literal.text).join("");
      return null;
    };
    const literals = (node) => {
      if (!node) return [];
      if (ts.isParenthesizedExpression(node)) return literals(node.expression);
      if (ts.isConditionalExpression(node)) return [...literals(node.whenTrue), ...literals(node.whenFalse)];
      if (ts.isBinaryExpression(node) && [ts.SyntaxKind.BarBarToken, ts.SyntaxKind.QuestionQuestionToken, ts.SyntaxKind.AmpersandAmpersandToken].includes(node.operatorToken.kind)) return [...literals(node.left), ...literals(node.right)];
      if (ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.PlusToken) return [...literals(node.left), ...literals(node.right)];
      const t = literalText(node);
      return t === null ? [] : [{ node, text: t }];
    };
    /** True when a literal sits where code, not UI, reads it (imports, keys, selectors, logs…). */
    const codeContext = (node) => {
      for (let p = node.parent, child = node; p; child = p, p = p.parent) {
        if (ts.isImportDeclaration(p) || ts.isExportDeclaration(p) || ts.isLiteralTypeNode(p) || ts.isCaseClause(p) || ts.isElementAccessExpression(p) || ts.isJsxAttribute(p)) return true;
        if (ts.isPropertyAssignment(p) && child === p.initializer) return true; // USER_PROPS handled above
        if (ts.isPropertyAssignment(p) && child === p.name) return true;
        if (ts.isBinaryExpression(p) && [ts.SyntaxKind.EqualsEqualsEqualsToken, ts.SyntaxKind.ExclamationEqualsEqualsToken, ts.SyntaxKind.EqualsEqualsToken, ts.SyntaxKind.ExclamationEqualsToken, ts.SyntaxKind.InKeyword].includes(p.operatorToken.kind)) return true;
        if (ts.isCallExpression(p) || ts.isNewExpression(p)) {
          const callee = p.expression.getText(source);
          if (/^(console\.|new Error|Error|fetch|import|require|document\.|window\.|localStorage|sessionStorage|querySelector|.*\.(querySelector(All)?|closest|matches|setAttribute|getAttribute|addEventListener|removeEventListener|postMessage|getItem|setItem|removeItem|test|match|replace|split|startsWith|endsWith|includes|indexOf|createElement|setProperty|getPropertyValue|toggle|add|remove|contains|log|warn|error|debug|info|get|set|has|delete|open|navigate|push|goto)$)/.test(callee) || /\b(Error|RegExp|URL|URLSearchParams|Request|Blob|File|Worker)$/.test(callee)) return true;
          if (USER_CALLS.has(callee.split(".").pop())) return true;
          return false;
        }
        if (ts.isJsxElement(p) || ts.isJsxExpression(p) || ts.isBlock(p) || ts.isSourceFile(p)) return false;
      }
      return false;
    };
    const visit = (node) => {
      if (ts.isJsxText(node)) {
        if (LETTER.test(node.text.trim())) report(node, "JSX text");
      } else if (ts.isJsxAttribute(node)) {
        const name = node.name.getText(source);
        if (USER_ATTRS.has(name) && node.initializer) {
          const init = ts.isJsxExpression(node.initializer) ? node.initializer.expression : node.initializer;
          for (const l of literals(init)) if (LETTER.test(l.text)) report(l.node, `${name}=`);
        }
      } else if (ts.isJsxExpression(node) && node.parent && (ts.isJsxElement(node.parent) || ts.isJsxFragment(node.parent))) {
        for (const l of literals(node.expression)) if (LETTER.test(l.text)) report(l.node, "JSX child");
      } else if (ts.isPropertyAssignment(node)) {
        const name = node.name.getText(source).replace(/['"]/g, "");
        if (USER_PROPS.has(name)) for (const l of literals(node.initializer)) if (looksLikeText(l.text)) report(l.node, `${name}:`);
      } else if (ts.isCallExpression(node)) {
        const callee = node.expression.getText(source).split(".").pop();
        if (USER_CALLS.has(callee)) for (const l of literals(node.arguments[0])) if (looksLikeText(l.text)) report(l.node, `${callee}()`);
      } else if ((ts.isStringLiteral(node) || ts.isNoSubstitutionTemplateLiteral(node) || ts.isTemplateExpression(node)) && readsAsSentence(literalText(node)) && !codeContext(node)) {
        report(node, "text");
      }
      ts.forEachChild(node, visit);
    };
    visit(source);
  }
  return findings;
}

const SWIFT_CALLS = /\b(Text|Button|Label|Toggle|TextField|SecureField|Link|Section|Menu|Picker|Stepper|ProgressView|LabeledContent|ShareLink|navigationTitle|accessibilityLabel|accessibilityHint|accessibilityValue|help|confirmationDialog|alert|ContentUnavailableView)\(\s*"((?:[^"\\]|\\.)*)"/g;
const SWIFT_PROPS = /\b(label|title|subtitle|message|placeholder|hint|caption|accessibilityLabel|heading|prompt|cta|kicker|actionLabel|confirmLabel|emptyText|detail|summary|notice|body|explanation)\s*[:=]\s*"((?:[^"\\]|\\.)*)"/g;
const SWIFT_NON_UI = /accessibilityIdentifier|\bprint\(|Logger|\blog\.|os_log|fatalError|assert|precondition|\bImage\(|systemName:|forKey|UserDefaults|NSLog|throw |Notification\.Name|URL\(string|\.appending|predicate|#Preview|identifier:|named:|DispatchQueue\(label|withName|debugDescription|forResource|fileName|ofType|\bkey:|\bid:/;
const SWIFT_FALLBACK =/\?\?\s*"((?:[^"\\]|\\.)*)"/g;
/** Remove Swift interpolation while keeping literal words, including up to nested call depths. */
function swiftLiteralText(value) {
  let plain = "";
  for (let i = 0; i < value.length; i++) {
    if (value[i] !== "\\" || value[i + 1] !== "(") {
      plain += value[i];
      continue;
    }
    let depth = 1;
    for (i += 2; i < value.length && depth > 0; i++) {
      if (value[i] === "(") depth++;
      if (value[i] === ")") depth--;
    }
    i--;
    plain += " ";
  }
  return plain;
}
const isSvgPath = (value) => /^[Mm][\s.,0-9+\-EeMmZzLlHhVvCcSsQqTtAa]+$/.test(value);
function lintSwift(files, ignore) {
  const findings = [];
  for (const file of files) {
    const rel = relative(root, file);
    if (ignore[rel]) continue;
    const text = readFileSync(file, "utf8");
    const skip = ignoredLines(text);
    if (skip.file) continue;
    text.split("\n").forEach((line, i) => {
      if (skip.set.has(i + 1) || /^\s*\/\//.test(line) || /^\s*(case|static let|let)\s+\w+\s*=\s*"[a-z_.-]*"\s*$/.test(line)) return;
      const code = line.replace(/\/\/.*$/, "");
      const hit = (what, s) => findings.push({ file: rel, line: i + 1, what: `${what}: ${line.trim().slice(0, 90)}` });
      for (const m of code.matchAll(SWIFT_CALLS)) if (LETTER.test(swiftLiteralText(m[2]))) hit(`${m[1]}("…")`, m[2]);
      for (const m of code.matchAll(SWIFT_PROPS)) if (looksLikeText(m[2].replace(/\\\([^)]*\)/g, " x "))) hit(`${m[1]}: "…"`, m[2]);
      for (const m of code.matchAll(SWIFT_FALLBACK)) if (looksLikeText(m[1].replace(/\\\([^)]*\)/g, " x "))) hit(`?? "…"`, m[1]);
      // Any other literal that reads as a sentence or a capitalised label, outside code-only contexts.
      if (!SWIFT_NON_UI.test(code)) {
        for (const m of code.matchAll(/(?<![\w#])"((?:[^"\\]|\\.)*)"/g)) {
          const plain = swiftLiteralText(m[1]);
          if (!isSvgPath(plain) && looksLikeText(plain) && !/^[\p{Lu}][\p{Ll}]+(?:[\p{Lu}][\p{Ll}]+)+$/u.test(plain) && !/^[\p{Lu}][\w-]*$/u.test(plain.trim()) && !findings.some((f) => f.file === rel && f.line === i + 1))
            hit(`"…"`, m[1]);
        }
      }
    });
  }
  return findings;
}

function lintTargets(paths) {
  const webRoots = [join(frontend, "src")];
  const swiftRoots = ["apple/SocialHub/Sources", "apple/SocialHubWatch/Sources", "apple/SocialHubNotifications", "apple/SocialHubKit/Sources"].map((p) => join(root, p));
  const webTest = (p) => /\.(tsx?|ts)$/.test(p) && !/\.(preview|generated|d)\.ts$/.test(p) && !/\.spec\.|\/i18n\/|\/generated\//.test(p);
  const swiftTest = (p) => p.endsWith(".swift") && !/\.generated\.swift$|Preview(s)?\.swift$|\/Tests\//.test(p);
  let web = webRoots.flatMap((r) => walk(r, webTest));
  let swift = swiftRoots.flatMap((r) => walk(r, swiftTest));
  if (paths.length) {
    const want = paths.map((p) => resolve(process.cwd(), p));
    const keep = (f) => want.some((w) => f === w || f.startsWith(w + "/"));
    web = web.filter(keep); swift = swift.filter(keep);
  }
  return { web, swift };
}

async function lint(paths, report) {
  const ignore = existsSync(ignoreFile) ? JSON.parse(readFileSync(ignoreFile, "utf8")) : {};
  const { web, swift } = lintTargets(paths);
  const findings = [...(await lintWeb(web, ignore)), ...lintSwift(swift, ignore)];
  if (report) {
    const counts = {};
    for (const f of findings) counts[f.file] = (counts[f.file] ?? 0) + 1;
    for (const [file, n] of Object.entries(counts).sort((a, b) => b[1] - a[1])) console.log(`${String(n).padStart(5)}  ${file}`);
  } else for (const f of findings) console.log(`${f.file}:${f.line}: hard-coded UI string (${f.what})`);
  return findings;
}

// ---------------------------------------------------------------- Swift references
/** Reads the top-level arguments of a Swift call, including nested calls and collection literals. */
function swiftCallArguments(text, afterName) {
  const opening = /^\s*\(/.exec(text.slice(afterName));
  if (!opening) return null;
  let start = afterName + opening[0].length;
  const args = [];
  let depth = 0;
  let quoted = false;
  for (let i = start; i < text.length; i++) {
    const ch = text[i];
    if (quoted) {
      if (ch === "\\") i++;
      else if (ch === '"') quoted = false;
      continue;
    }
    if (ch === '"') quoted = true;
    else if ("([{".includes(ch)) depth++;
    else if (")]}".includes(ch)) {
      if (depth > 0) depth--;
      else {
        const last = text.slice(start, i).trim();
        if (last) args.push(last);
        return args;
      }
    } else if (ch === "," && depth === 0) {
      args.push(text.slice(start, i));
      start = i + 1;
    }
  }
  return null;
}

/**
 * The app target only compiles on the Mac, so check here that every `L10n.Ns.key` used in Swift
 * exists and is used the right way: a property without arguments, a function with its labels.
 */
function checkSwiftReferences(swiftSource) {
  const defs = new Map(); // "Ns.key" → null (property) | "label1,label2"
  let ns = null;
  for (const line of swiftSource.split("\n")) {
    const e = line.match(/^    public enum (\w+) \{/);
    if (e) ns = e[1];
    const v = line.match(/public static var `?(\w+)`?: String/);
    if (v && ns) defs.set(`${ns}.${v[1]}`, null);
    const f = line.match(/public static func `?(\w+)`?\(([^)]*)\) -> String/);
    if (f && ns) defs.set(`${ns}.${f[1]}`, f[2].split(",").map((p) => p.trim().split(":")[0]).join(","));
  }
  const files = ["apple/SocialHub", "apple/SocialHubWatch", "apple/SocialHubNotifications", "apple/SocialHubKit", "apple/SocialHubUITests", "apple/SocialHubMacUITests", "apple/SocialHubWatchUITests"]
    .flatMap((d) => walk(join(root, d), (p) => p.endsWith(".swift") && !p.endsWith(".generated.swift")));
  const builtin = new Set(["string", "format", "plural", "segments", "plain", "languages", "rightToLeft", "language", "locale", "preference", "setPreference", "override", "systemLanguage", "isRightToLeft", "use", "didChange", "Arg", "Forms", "bundle", "lookup", "deviceLocale", "pinDeviceLocale"]);
  for (const file of files) {
    const text = readFileSync(file, "utf8").replace(/\/\/.*$/gm, "");
    for (const m of text.matchAll(/\bL10n\.([A-Z]\w*)\.`?(\w+)`?/g)) {
      const [, space, name] = m;
      if (space === "Arg" || space === "Forms") continue;
      const id = `${space}.${name}`;
      const line = text.slice(0, m.index).split("\n").length;
      const where = `${relative(root, file)}:${line}`;
      if (!defs.has(id)) { fail(`${where}: L10n.${id} does not exist (see Strings.generated.swift)`); continue; }
      const want = defs.get(id);
      const args = swiftCallArguments(text, m.index + m[0].length);
      if (want === null && args) fail(`${where}: L10n.${id} is a property, not a function`);
      if (want !== null) {
        if (!args) { fail(`${where}: L10n.${id} needs arguments (${want})`); continue; }
        const got = args.map((a) => (a.match(/^\s*(\w+)\s*:/) ?? [])[1] ?? "_").join(",");
        if (got !== want) fail(`${where}: L10n.${id}(${got.replace(/,/g, ":, ")}:) does not match (${want.replace(/,/g, ":, ")}:)`);
      }
    }
    for (const m of text.matchAll(/\bL10n\.([a-z]\w*)/g)) if (!builtin.has(m[1])) fail(`${relative(root, file)}: L10n.${m[1]} is not part of L10n`);
  }
}

// ---------------------------------------------------------------- main
function writeIfChanged(path, content, checkOnly) {
  const old = existsSync(path) ? readFileSync(path, "utf8") : null;
  if (old === content) return false;
  if (checkOnly) { fail(`${relative(root, path)} is stale: run node frontend/scripts/i18n.mjs build`); return true; }
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, content);
  console.log(`wrote ${relative(root, path)}`);
  return true;
}

const [command = "check", ...rest] = process.argv.slice(2);
if (command === "lint") {
  const report = rest.includes("--report");
  const findings = await lint(rest.filter((a) => !a.startsWith("--")), report);
  console.log(`${findings.length} hard-coded UI string(s)`);
  process.exit(findings.length ? 1 : 0);
}
if (command === "extract") { await extract(rest); process.exit(0); }
if (!["build", "check", "report"].includes(command)) { console.error("usage: i18n.mjs build|check|report|lint [--report] [paths…]|extract <paths…>"); process.exit(2); }
const catalog = loadCatalog();
const parsed = validate(catalog);
if (command === "report") { report(catalog); for (const n of missingNotes) console.log(n); process.exit(errors.length ? 1 : 0); }
if (!errors.length) {
  const checkOnly = command === "check";
  writeIfChanged(OUT_TS, generateTs(catalog, parsed), checkOnly);
  writeIfChanged(OUT_MANIFEST, generateManifest(catalog), checkOnly);
  const apple = generateApple(catalog, parsed);
  writeIfChanged(OUT_XCSTRINGS, apple.xcstrings, checkOnly);
  writeIfChanged(OUT_SWIFT, apple.swift, checkOnly);
  checkSwiftReferences(apple.swift);
}
if (command === "check" && !process.argv.includes("--no-lint")) {
  const findings = await lint([], false);
  if (findings.length) fail(`${findings.length} hard-coded UI string(s): move them into frontend/src/lib/i18n/messages (docs/i18n.md)`);
}
if (process.argv.includes("--warnings")) for (const w of warnings) console.warn(`warning: ${w}`);
for (const e of errors) console.error(`error: ${e}`);
const keys = Object.keys(catalog.catalog[SOURCE]).length;
console.log(`${keys} keys × ${LANGS.length} languages${warnings.length ? `, ${warnings.length} same-as-English (--warnings)` : ""}${errors.length ? `, ${errors.length} error(s)` : ", ok"}`);
process.exit(errors.length ? 1 : 0);
