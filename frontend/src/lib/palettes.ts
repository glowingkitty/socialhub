import tokens from "./design/tokens.json";
import type { PlainMessageKey } from "#lib/i18n";

const copy: Record<string, { nameKey: PlainMessageKey; descriptionKey: PlainMessageKey }> = {
  terracotta: { nameKey: "settings.paletteTerracotta", descriptionKey: "settings.paletteTerracottaDescription" },
  lagoon: { nameKey: "settings.paletteLagoon", descriptionKey: "settings.paletteLagoonDescription" },
  orchid: { nameKey: "settings.paletteOrchid", descriptionKey: "settings.paletteOrchidDescription" },
};
export const palettes = tokens.palettes.map(palette => ({ ...palette, ...copy[palette.id] }));
export function paletteFrom(value: string | null): string {
  return palettes.find((palette) => palette.id === value)?.id ?? tokens.defaultPalette;
}
