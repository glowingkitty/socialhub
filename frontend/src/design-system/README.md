# Design system

The catalog and generator are reusable. Copy this directory into another React project and provide its token data, component specimens and layout rules in a project adapter. The catalog takes React nodes and token metadata as inputs. It keeps preview changes in component state and exports instructions as text.

## SocialHub integration

Open `/design` directly. The route uses the application’s existing stylesheet and real component specimens, and starts from sample data. The page carries the site’s noindex metadata. The shared source is `frontend/src/lib/design/tokens.json`.

```sh
node frontend/src/design-system/generate.mjs frontend/src/lib/design/tokens.json frontend/src/lib/design/generated apple/SocialHubKit/Sources/SocialHubKit/DesignTokens.generated.swift
```

Append `--check` to verify that the generated files match the source. Commit the source and generated outputs together. Use named palette roles for colours, the shared scales for common values, and component aliases for decisions that apply to one component. Keep feature-specific measurements near their component.

The source represents colours as sRGB hex, font sizes as logical sizes, dimensions as logical lengths, durations in milliseconds, curves as four coordinates, and shadows as offsets, blur and a colour role. The web exporter translates font sizes into rem and Apple uses points with Dynamic Type where applicable. A Compose exporter can map the same data to Color, dp, sp, milliseconds and CubicBezierEasing.

## The refined design

`tokens.json` also holds `refined`: the colours, type sizes, radii and shadows of the binding design
(`docs/ui/refined`), written into `tokens.css` under `[data-design="refined"]` for the web only.
`tests/unit/refined-tokens.spec.ts` compares the colours with the boards' own dictionaries. Lagoon and
Orchid have no board: they keep their colours, with quieter lines and darker small text.

`?design=refined` turns it on in a browser and `?design=current` off (`src/lib/refined.ts`). Its
Lucide icons are generated from the frozen files:

```sh
node frontend/src/design-system/icons.mjs docs/ui/refined/icons/lucide frontend/src/lib/design/generated/lucide.ts
```

Shared parts: `SectionHeader` (`kicker`), `RoundButton`, `ActionRow`, `ProfileSections` (`icon`),
`ChoicePills`, `InterestChips`, `BottomSheet` (`picture`, `tint`, `note`), `BottomNav`, `TopBar`,
`ViewControls`, `ItemCard` (through `GatheringCard`) and `MetCard`. Open a preview with
`/dev/preview/<Component>?chrome=0&design=refined`; `frontend/scripts/refined-shots.mjs` photographs
all of them at three widths, dark and light.

## Sheets and action menus

The binding design is [the refined design](../../../docs/ui/refined/README.md). Creation starts in a
sheet that slides up over the dimmed app: a bottom sheet on the phone, a floating card on iPad and
laptop. The post box is the exception and opens in place at the top of Posts. Respect Reduce Motion.
Use web `BottomSheet` and SwiftUI `BottomSheet`. Use the shared modal or menu backdrop for all other
app-owned overlays. System-owned
pickers and permission prompts follow their platform presentation.

Open the requested destination directly. Add an intermediate chooser only when the owner has
explicitly requested one. In People, the plus opens Add contact and the scanner's Import instead
link opens the contact import flow.

Every labelled action has a glyph from the app's icon set, including message long-press menus,
other options menus, lists and choosers.
Social networks are shown in one colour. Solid dots can communicate
status, selection or pagination. They cannot represent an action.
