import tokens from "./design/tokens.json";

export const palettes = tokens.palettes;
export function paletteFrom(value: string | null): string {
  return palettes.find((palette) => palette.id === value)?.id ?? tokens.defaultPalette;
}
