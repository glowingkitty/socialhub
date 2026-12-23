// Static checks for settings pages (owner, 23 Dec 2026: settings must stay readable at a glance;
// rules in docs/specs/settings-design.md). Part of `pnpm --dir frontend check`.
// 1. Web and Apple draw the same settings icons: SETTINGS_GLYPHS (SettingsGlyph.tsx) and
//    SettingsGlyph.swift hold the same names and path strings.
// 2. A file that uses the shared settings row draws no browser control next to it: no
//    <select>, no visible checkbox or radio (the row's own hidden input is in SettingsRow.tsx).
// The rendered rules (length limits in every language, one left edge, no walls of text) are
// checked in the browser by tests/flows/settings-readability.spec.ts.
import { readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const read = (file) => readFileSync(path.join(root, file), "utf8");
const problems = [];

const web = Object.fromEntries([...read("frontend/src/lib/components/SettingsGlyph.tsx").matchAll(/^ {2}(\w+): "([^"]+)",$/gm)].map((m) => [m[1], m[2]]));
const apple = Object.fromEntries([...read("apple/SocialHubKit/Sources/SocialHubKit/SettingsGlyph.swift").matchAll(/^ {8}case \.(\w+): "([^"]+)"$/gm)].map((m) => [m[1], m[2]]));
for (const name of new Set([...Object.keys(web), ...Object.keys(apple)])) {
  if (web[name] !== apple[name]) problems.push(`settings glyph "${name}" differs between SettingsGlyph.tsx and SettingsGlyph.swift`);
}
if (Object.keys(web).length < 10) problems.push("SettingsGlyph.tsx: no glyphs found (format changed?)");

const dir = "frontend/src/lib/components";
for (const file of readdirSync(path.join(root, dir))) {
  if (!file.endsWith(".tsx") || file === "SettingsRow.tsx") continue;
  const source = read(`${dir}/${file}`);
  if (!/from "\.\/SettingsRow"/.test(source)) continue;
  // AppShell holds pages that are not converted yet: only the settings-row pages count there.
  const body = file === "AppShell.tsx" ? "" : source;
  for (const [pattern, what] of [[/<select\b/, "<select>"], [/type="checkbox"/, "a checkbox"], [/type="radio"/, "a radio button"]]) {
    if (pattern.test(body)) problems.push(`${dir}/${file} uses the shared settings row but also draws ${what}: use SettingsSwitchRow, SettingsChoiceRows or SettingsValueRow`);
  }
}

if (problems.length) {
  console.error(problems.map((p) => `settings check: ${p}`).join("\n"));
  process.exit(1);
}
console.log(`settings check: ${Object.keys(web).length} glyphs match on web and Apple; settings files use only the shared row`);
