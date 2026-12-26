# Refined design: shared SwiftUI parts

The Apple side of the web's refined design (`docs/ui/refined`, rules in its README). Area work
(Settings, People, Chats, Posts, Events, Projects) builds on these parts and adds no buttons, rows,
sheets or cards of its own.

## The switch

On by default since 26 Dec 2026 (UI tests start in the earlier design unless they ask). It is read once at start; a running app never changes design.

- Launch argument: `-SHLook refined` or `-SHLook current`. It wins and is not remembered.
- Stored choice: the switch in the design catalog (`-SHDesign` or `socialhub://design`, section "Refined
  design"). It counts from the next start.
- UI tests (`-SHUITest`) ignore the stored choice, so a test without the argument sees today's design.
- In code: `if RefinedDesign.isOn { … } else { … }`. Keep today's view untouched in the other branch, and
  keep its accessibility identifiers in the new one.

With the switch on, `\.theme` holds the refined colours everywhere, buttons and cards lose their shadow,
and the shell draws the new bar, plus button and view buttons. The share extension and widgets have
storage of their own and stay in today's design.

## Web part = Swift part

| Web (`frontend/src/lib`) | Swift |
| --- | --- |
| `refined.ts` `REFINED` | `RefinedDesign.isOn` (SocialHubKit) |
| `design/tokens.json` `refined` | `RefinedTokens` (SocialHubKit), `Theme.refined`, `RefinedText` |
| `--settings-you/safety/app/help` | `RefinedHue`, `.refinedHue(.you)` on a group |
| `--sheet-field` | `\.refinedField` |
| `components/Lucide.tsx` | `RefinedIcon(.mapPin)` |
| `refined-icons.ts`, `interest-icons.ts` | `RefinedIcons.glyph`, `.action`, `.section`, `.settings`, `.interestIcon(key:category:)` |
| `RoundButton` | `RefinedRoundButton` |
| `ActionRow`, `MainButton` | `RefinedActionRow`, `RefinedMainButton` |
| `SectionHeader` | `RefinedSectionHeader` |
| `BottomSheet` | `RefinedSheet`, opened with `.refinedSheet(isPresented:)` or `.refinedSheet(item:)` |
| `SheetArt` | `RefinedSheetArt` |
| `SettingsRow`: card, section | `RefinedCard`, `RefinedSettingsSection` |
| `SettingsSwitchRow`, link, value, button rows | `RefinedSwitchRow`, `RefinedLinkRow`, `RefinedValueRow`, `RefinedCommandRow` |
| `SettingsChoiceRows` | `RefinedChoiceRows`, on settings pages `RefinedSettingsChoices` |
| `SettingsSection` with "Learn more" | `RefinedSettingsBlock(title:more:status:)` |
| `SettingsGlyph` rows | `RefinedSettingsRow(.bell, …)`, `RefinedSettingsSwitch` |
| `SettingsSheetRow`, `SettingsValueRow` | `RefinedSettingsSheetRow`, `RefinedSettingsPickRow` |
| small button of a list | `RefinedSmallButton` |
| `RefinedSettingsMenu` | `RefinedSettingsScreen` in `Features/Settings/Refined/`, order and icons in `RefinedSettingsMenu` (SocialHubKit) |
| `ChoicePills` | `RefinedChoicePills` (one: `selection:`, several: `selections:`) |
| `ProfileCard`, `PersonGrid` | `RefinedPersonTile`, `RefinedTileGrid` |
| `ItemCard` | `RefinedItemCard` |
| `.back`, `PaneClose` | `RefinedBackPill`, through `Breadcrumb` |
| `ProfileSections` | `RefinedTabLabel`, `RefinedTabLine`, through `ProfileSections` (new: `icon:`) |
| `OpenedItem` (`OpenedPage`, `MapCard`, `PictureMosaic` …) | `OpenedPage`, `OpenedBlock`, `OpenedMapCard`, `PictureMosaic` … in `Features/Events/Opened` |
| `FormSheet` (`SheetRow`, `SheetToggle`, `SheetIcon` …), `MonthCalendar` | `RefinedFormField`, `RefinedFormRow`, `RefinedFormSwitch`, `RefinedFormOption`, `RefinedFormAdd` …, `RefinedMonthCalendar` |
| `BottomNav` | `RefinedBottomBar`, through `BottomNav` |
| `.add-fab` | `RefinedAddButton`, through `FloatingAddButton` |
| `ViewControls` | `RefinedViewButtons`, through `SectionViewButtons` |

## Rules worth knowing

- An icon-only button has no text beneath it. `label` is its name for VoiceOver and the pointer's hint on a Mac.
- Only floating things cast a shadow: `.refinedFloat()`.
- Texts come in as parameters. The parts hold none except "Close", "On", "Off" and the bar's names.
- Fonts are `RefinedText` and grow with the system's text size. At the accessibility sizes the action row,
  settings value, item card and sheet header change their layout; the bar's words stay small and show large
  on a long press (iPhone and iPad).
- With Reduce Motion the sheet fades instead of sliding and the view buttons don't slide.
- On a Mac a sheet's content is taken once when it opens. What changes while it is open belongs into a view
  of its own, a binding or an observable model. `RefinedSettingsSheetRow` does this by itself: its closure may
  read the row's own state.
- The colour of a tile comes from `tile:` or `icon:`; `RefinedTile` also takes a drawing, a picture, a colour
  or a network's sign.

## Colours, sizes and icons are generated

`node apple/scripts/refined-design.mjs` reads the web's files and writes
`SocialHubKit/Sources/SocialHubKit/Refined/*.generated.swift`; `--check` only compares. The current files
come from the web branch of the refined design, not from the older copies beside this commit, so use
`--web <checkout>` until that branch has landed. An icon the set lacks is first added on the web.

## Not verified

- Nothing in this folder has been compiled or run: the files were only read by the Swift parser on Linux,
  which finds wrong syntax but no wrong types. No simulator, no screenshot, no VoiceOver, no Dynamic Type
  check, on iPhone, iPad or Mac.
- Compiled and tested on Linux: the SocialHubKit files (switch rules, colours, every icon drawing, mapping).
- To look at first: opening and closing a sheet (iPhone, iPad, Mac), the keyboard in a sheet, the pill row's
  fade in right-to-left languages, the place of the filter panel above the new pill.

## Not built

- Settings: "Learn more about the app" (the Apple app has no such page), and the bar beneath the menu while a
  page is open on a wide screen (the settings cover it). Plans, moderation status, downloaded models and the
  security dialogs keep today's look inside the new pages.
- The search button of the view pill in the shell: search stays in the filter panel until the search page exists.
- Interest chips, post box, and the web's hover effects.
- Between 730 and 800 points width the view buttons sit above the bar; the web puts them beside it from 700.
