// Static checks for the refined design's settings (docs/specs/settings-design.md). Part of
// `pnpm --dir frontend check`.
// 1. Web and Apple draw the same settings icons, once Apple has them: SETTINGS_GLYPHS
//    (SettingsGlyph.tsx) and SettingsGlyph.swift hold the same names and path strings.
// 2. The settings pages draw no browser control: no <select>, no checkbox or radio of their own
//    (the row's hidden input is in SettingsRow.tsx).
// Length limits and layout are checked in the browser (tests/flows/refined-settings).
import { existsSync, readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const read = (file) => readFileSync(path.join(root, file), "utf8");
const problems = [];

const web = Object.fromEntries([...read("frontend/src/lib/components/SettingsGlyph.tsx").matchAll(/^ {2}(\w+): "([^"]+)",$/gm)].map((m) => [m[1], m[2]]));
if (Object.keys(web).length < 10) problems.push("SettingsGlyph.tsx: no glyphs found (format changed?)");
const swift = "apple/SocialHubKit/Sources/SocialHubKit/SettingsGlyph.swift";
if (existsSync(path.join(root, swift))) {
  const apple = Object.fromEntries([...read(swift).matchAll(/^ {8}case \.(\w+): "([^"]+)"$/gm)].map((m) => [m[1], m[2]]));
  for (const name of new Set([...Object.keys(web), ...Object.keys(apple)])) {
    if (web[name] !== apple[name]) problems.push(`settings glyph "${name}" differs between SettingsGlyph.tsx and SettingsGlyph.swift`);
  }
}

const dir = "frontend/src/lib/components/refined-settings";
for (const file of readdirSync(path.join(root, dir))) {
  const source = read(`${dir}/${file}`);
  for (const [pattern, what] of [[/<select\b/, "a <select>"], [/type=(?:"(?:checkbox|radio)"|\{"(?:checkbox|radio)"\})/, "a checkbox or radio button"]]) {
    if (pattern.test(source)) problems.push(`${dir}/${file} draws ${what}: use SettingsSwitchRow, SettingsChoiceRows or SettingsValueRow`);
  }
}

if (problems.length) {
  console.error(problems.map((p) => `settings check: ${p}`).join("\n"));
  process.exit(1);
}
console.log(`settings check: ${Object.keys(web).length} glyphs; the refined settings use only the shared row`);
