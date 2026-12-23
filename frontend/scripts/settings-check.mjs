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

// Raw checkboxes and radio buttons outside the shared row (owner, 23 Dec 2026): only these
// files, from before the rule, still draw their own (most hide the input behind a custom chip
// or card). The list only shrinks: a new file uses SettingsSwitchRow / SettingsChoiceRows, and a
// converted file is removed here (the check fails while a listed file no longer has one).
const RAW_CONTROLS = new Set([
  "AiMediaToggle.tsx", "CatchUpSettings.tsx", "ChatInfo.tsx", "ChatMessageActions.tsx", "CheckinSheet.tsx",
  "CommunityCreateSheet.tsx", "CommunityDetailSheet.tsx", "CommunityReviewSettings.tsx", "CrosspostPicker.tsx",
  "EventComposer.tsx", "FilterPanel.tsx", "GroupJoinPanel.tsx", "InterestFilter.tsx", "LocalProfileForm.tsx",
  "OwnAbout.tsx", "OwnBirthday.tsx", "PeopleLocation.tsx", "PostAudienceDialog.tsx", "PostComposer.tsx",
  "PostPoll.tsx", "PrivacyDialogs.tsx", "ProfileLinkPanel.tsx", "ProfileScreenshotImport.tsx",
  "ProjectComposer.tsx", "ReportDialog.tsx", "ShareProfile.tsx", "SignalImport.tsx", "StickerPacksDialog.tsx",
]);
const raw = /type=(?:"(?:checkbox|radio)"|\{"(?:checkbox|radio)"\})/;
for (const file of readdirSync(path.join(root, dir))) {
  if (!file.endsWith(".tsx") || file === "SettingsRow.tsx") continue;
  const has = raw.test(read(`${dir}/${file}`));
  if (has && !RAW_CONTROLS.has(file)) problems.push(`${dir}/${file} draws a browser checkbox or radio: use SettingsSwitchRow or SettingsChoiceRows (docs/specs/settings-design.md)`);
  if (!has && RAW_CONTROLS.has(file)) problems.push(`${dir}/${file} no longer draws a raw checkbox or radio: remove it from RAW_CONTROLS in scripts/settings-check.mjs`);
}

if (problems.length) {
  console.error(problems.map((p) => `settings check: ${p}`).join("\n"));
  process.exit(1);
}
console.log(`settings check: ${Object.keys(web).length} glyphs match on web and Apple; settings files use only the shared row; no new raw checkbox or radio`);
