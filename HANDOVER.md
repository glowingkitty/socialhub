# i18n handover (11 Dec 2026, Claude → Codex)

Owner scope change (Marco, 11 Dec): **English and German only for now.** Keep the structure ready for
more languages (a folder per language, the generator, fallback.json), but drop Spanish and French:
after merging the area branches delete `frontend/src/lib/i18n/messages/{es,fr}/` and
`context` notes that mention them, run `node frontend/scripts/i18n.mjs build`, and trim es/fr from
docs/i18n.md and tests.

## Branches on origin (pushed under `i18n-v2*`)
The work was rebased onto origin/main b9ae9d7e, so it lives on new branch names; the older
`i18n`, `i18n-posts`, `i18n-calls-voice-stickers`, `i18n-events-spaces-maps` on origin are the
pre-rebase versions and can be deleted once v2 is merged.
- `i18n-v2` — foundation (this branch). Local worktree `.local/wt-i18n`.
- `i18n-v2-<area>` — one per area, branched from the foundation. Local worktrees `.local/wt-i18n-<area>`.

## Done on `i18n-v2`
- Shared ICU catalog `frontend/src/lib/i18n/messages/<lang>/<ns>.json` + translator notes in
  `context/<ns>.json`; generator/checker/lint `frontend/scripts/i18n.mjs`
  (build | check | report | lint [--report] | extract) writes `keys.generated.ts`,
  `manifest.generated.json`, Apple `Localizable.xcstrings` and `SocialHubKit/L10n/Strings.generated.swift`;
  validates ICU, plurals, placeholders and Swift `L10n.*` references; fails on hard-coded UI strings.
- Web runtime `#lib/i18n` (per-language per-namespace hashed JSON, lazy load, Cache API, no
  wrong-language first paint, pseudo-locales en-XA / ar-XB, `?lang=`) and `format.ts` (Intl).
- Apple runtime `L10n` / `L10nFormat` in SocialHubKit, `LanguageRoot`, `RichText`; language setting under
  Appearance (web `LanguageSetting.tsx`, Apple `LanguageSettingView.swift`).
- RTL-ready CSS (logical properties); docs/i18n.md (glossary, du-form, legal texts English-only,
  "add a language in under an hour"); AGENTS.md rule.
- Last code commit `428c0ee5` is WIP and **unchecked**: Node unit-spec support (`index.ts` works without
  `import.meta.glob`; `playwright.config.ts` preloads English into `globalThis.__SOCIALHUB_I18N_EN__`).
  Run `pnpm --dir frontend check` first.

## Area branches
Finished (agent report: lint 0 in own files, tsc and Kit build pass):
- `i18n-v2-events-spaces-maps` (events, spaces, places; 432 keys)
- `i18n-v2-watch-notify-server` (notifications, watch; service-worker texts, NSE language via keychain,
  iPhone→Watch language via WatchConnectivity)
Committed, agent stopped before its report (review before merge):
- `i18n-v2-account-privacy-legal`, `i18n-v2-calls-voice-stickers`, `i18n-v2-people-contacts`
Parked WIP (last commit "i18n WIP … parked mid-work, not yet checked"):
- `i18n-v2-shell-settings`, `i18n-v2-chats`, `i18n-v2-posts`, `i18n-v2-profile`
- `i18n-v2-server` (build.rs + i18n.rs, account language, localized emails/push; status unknown)

Agent brief and per-area file lists: `.local/i18n/BRIEF.md`, `.local/i18n/areas/*.txt` (gitignored, dev host).

## Left
1. Finish parked areas (`node frontend/scripts/i18n.mjs lint --report <paths>`), German only.
2. Merge area branches into `i18n-v2` (regenerate generated files, don't hand-merge them); dedupe keys
   (e.g. `places.closeFilters` vs `shell.*`); switch leftovers the agents flagged: Kit `PushTest.swift` →
   `notifications.test*`; `Items.swift` → `events.*`; `PrivateProfile.swift` → `places.*`;
   `empty-states.ts` → `events.empty*`/`spaces.empty*`; `social.ts` banners → `notifications.banner*`;
   `ModerationStatus.swift` ModerationCopy banner*; `WatchNavigation.swift` titles.
3. `pnpm --dir frontend check` to zero; layout check of long German strings (RSVP capsules, Watch
   badges/pills, ask-card buttons, tab bar).
4. Server: finish `i18n-v2-server`; clients send the language through the core.
5. Tests: Playwright i18n spec (en/de, only the active locale loads, switch without reload, pseudo-locale),
   Apple LocalizationUITests (simulator only); bundle size vs base (`.local/i18n/measure.sh`; base initial
   JS gzip 711 895 B); E2B suites; merge to main; staging; TestFlight queue; Discord done with DE
   screenshots; apple/README.md parity notes.


## Codex continuation

The area branches above were integrated into the existing `i18n` worktree and pushed
to `origin/i18n-v2`. English and German are the supported product languages. The catalog
and gate cover both, with pseudo-locales for layout checks. The current branch includes
the newer Communities, post documents, chat backups, and native read-aloud copy from main.

The Apple README lists localization cases written but unrun and the native proof still
pending. The legal documents remain in English with a localized notice. The German
formal-notice email wording is marked for legal review in the translator context.

The proof flow is `frontend/scripts/proof-steps/language-settings.mjs`, and the Apple comparison
state is `settings-language-german`. The real-server language checks are in
`crates/socialhub-server/tests/language.rs`. TestFlight uses the shared batch request
against the verified commit on main.
