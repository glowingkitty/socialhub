import type { MessageKey as AnyMessageKey, MessageParams } from "#lib/i18n";
/** A message key without placeholders. */
type MessageKey = { [K in AnyMessageKey]: MessageParams[K] extends undefined ? K : never }[AnyMessageKey];
/** Names and descriptions are message keys, translated where they show (Settings → Appearance). */
export const palettes: readonly { id: string; nameKey: MessageKey; descriptionKey: MessageKey; swatch: string }[] = [{id:'terracotta',nameKey:'settings.paletteTerracotta',descriptionKey:'settings.paletteTerracottaDescription',swatch:'#b85b3d'},{id:'lagoon',nameKey:'settings.paletteLagoon',descriptionKey:'settings.paletteLagoonDescription',swatch:'#167b80'},{id:'orchid',nameKey:'settings.paletteOrchid',descriptionKey:'settings.paletteOrchidDescription',swatch:'#8253a3'}];
export function paletteFrom(value:string|null):string {return palettes.some(p=>p.id===value)?value!:'terracotta';}
