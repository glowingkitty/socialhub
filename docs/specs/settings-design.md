# Settings and option lists: readable at a glance

> **Where this applies (25 Dec 2026).** Only to the refined design, behind its switch: the pages in
> `frontend/src/lib/components/refined-settings/`. Today's settings are unchanged until the owner decides.
> The refined section at the end lists the boards and the differences from them.

Owner decision, 23 Dec 2026 ("the settings are too much of a wall of text … and this has to be
ensured"; the new style approved the same day: "much better than before, approved"). This page is
the rule for every settings page and option list, on the web and in the Apple app (iPhone, iPad,
Mac). The checks at the end enforce it.

## What a settings page looks like

- **Sections with a large icon heading** (`SettingsSection` / `SettingsSection` in Swift), grouped
  by what people look for, the most used first. Rows of one section sit in one card with hairlines.
- **One shared row** for every setting (`SettingsRow.tsx`, `SettingsRow.swift`):
  icon tile (40 px/pt) · short label · at most one short line · a trailing switch, current value
  with an arrow, check mark, or arrow. Labels share one left edge.
- **Choices** are full-width rows with an icon and a check mark in the app's colours
  (`SettingsChoiceRows`); a choice of more than about four options is a value row that opens them
  in the bottom sheet (`SettingsValueRow`). No browser `<select>`, radio button or checkbox is ever
  visible; the row keeps the real semantics (switch, radio group, selected trait) for screen
  readers and the keyboard.
- **Details on tap.** No sentence repeats the label. Explanations longer than one short line go
  behind the section's "Learn more" row or into a sheet (`SettingsSheetRow`): lists (blocked,
  declined), multi-part settings (check-ins), confirmations.
- **What must stay visible stays visible**, at most one tap away: consequences that can't be undone
  (they keep their confirmation), costs, and what others or the server can see. Something that is
  blocked right now (for example notifications blocked by the browser) is a `SettingsNotice` on
  the page itself.
- **Icons** are original line icons from `SettingsGlyph` (24×24 strokes, the same path strings on
  web and Apple), drawn in the palette's accent so they follow light and dark.
- **Words**: label at most 32 characters, the line under it at most 42 and on one line at phone
  width, a value at most 18, in every language (German is the longest so far). Plain words, no
  "Allow …", "Show when …" lead-ins where the switch already says it. Copy stays factual: a privacy
  claim says only what is live (ask the privacy owner before adding one).
- Behaviour, keys, defaults and server calls never change for layout work.

The Settings menu itself follows the same rules: its rows are `SettingsRow`s in titled cards
(You · Privacy and safety · App · Your data · Help and legal · Delete account), with the current
value where it helps (Appearance: Light). The order lives in `MENU_LAYOUT` (SettingsMenu.tsx) and
`SettingsGroup.allCases` (SettingsGroups.swift).

## Other screens

- **Profile-like screens** reuse `ProfileHeader` / `ProfileHeaderView`; they don't copy it.
- **Sheets with their own flow** (the lockdown sheet, sign-up) use the same rows and choice rows;
  their tap-to-open details may be longer than 42 characters, since they are already the detail.
- **Explanatory sheets** (lockdown, permissions, onboarding): one original SVG graphic in theme
  colours (no emoji, no stock or AI images; dark mode checked), a large heading, one sentence,
  then icon rows with details on tap. Their limits or consequences are at most one tap away and
  never only in a paragraph.
- **"Your profile taking shape" steps** (sign-up and similar) show the real `ProfileHeader`, the
  public version first and then the private one, so the difference is seen, not explained.
- **An irreversible choice inside a flow** (for example deleting saved places) keeps its own
  confirmation step, even when it is one of the choice rows.

## Proof

An agent looks at its own screenshots before sending them to Marco or attaching them anywhere:
every changed page at phone width, light and dark, English and German where the text changed.
Anything broken, cut off or misaligned is fixed first, or named in the message.

`frontend/scripts/proof-steps/settings-audit.mjs` captures every settings page screen by screen
(plus the check-ins sheet and a "Learn more" sheet):
`scripts/e2b.sh --proof-dir DIR proof --name settings-audit --hash people --steps frontend/scripts/proof-steps/settings-audit.mjs --devices phone [--theme dark]`.

## Checks

- `frontend/tests/flows/settings-readability.spec.ts` (Playwright, phone, en and de): every
  converted settings page and the menu: no visible browser checkbox, radio or select; label, line
  and value limits; the line fits on one line; one left edge per card; no paragraph over 140
  characters on the page. Pages not converted yet are in its `PENDING` list, which only shrinks.
- `frontend/scripts/settings-check.mjs` also keeps a list of the component files that still draw
  a browser checkbox or radio (from before the rule; most hide it behind a custom chip). No file
  may join it, and a converted file must leave it.
- `frontend/scripts/settings-check.mjs` (part of `pnpm --dir frontend check`): web and Apple
  settings icons are identical, and a file that uses the shared row draws no raw control.
- `frontend/tests/components/settings-row.spec.ts`: the row itself (one left edge, control inside
  the row, real semantics, keyboard).
- Apple: `SettingsGlyphTests` (SocialHubKit) and the UI tests that open each settings page.

## The refined design (TASK-9595, behind its switch)

Boards: `R2Settings`, `PadSettings`, `MacSettings`, `WSettings`, `R2Privacy`, `PadPrivacy`
([docs/ui/refined](../ui/refined/README.md)). Where they differ from the rules above, the boards win.

- Pages: `refined-settings/RefinedSettings.tsx`. Tests: `tests/flows/refined-settings/`, `refined-settings.spec.ts`.
- Menu (`RefinedSettingsMenu.tsx`): own profile, then You, Your safety, This app, Help. Each group has one
  icon colour (`--settings-you`, `-safety`, `-app`, `-help` in `tokens.json`), white Lucide icons, small
  text headings, no lines between rows. Menu rows are 60 px, page rows 68 px.
- It fills the screen; from 700 px one 560 px column; from 900 px, with a page open, the list with the
  tab bar on the left and the page in a rounded pane on the right.
- A setting without a row on the boards is a row at the end of the page it belongs to (`INSIDE`):
  Contacts in Storage and data, Request removal and About in Legal. Account lists its own pages
  (`inside: "account"`, [account-page.md](account-page.md)).
- Values come from real state (`settings-values.tsx`). Unknown shows nothing.
- Social networks are shown in one colour.
- Prices, plan texts and fees change only with the owner's own yes.

Different from the boards, because the board's text is not true in the app:

| Board | App | Why |
|---|---|---|
| Last active "Only the week, never the time" | "Only people you've met" | The app also says "Active today" ([last-seen.md](last-seen.md)) |
| Message requests "People nearby" | On or Off | It is a switch ([message-requests.md](message-requests.md)) |
| Recording mode | no row yet | Not on `dev` yet; add the row when it lands |
| Watch: Transcription | no row | The Watch has no such setting |

Still to do: iPhone, iPad, Mac and Apple Watch, once the shared Apple parts of the refined design exist.
