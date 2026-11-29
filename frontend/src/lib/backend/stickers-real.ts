/**
 * The sticker library of a live account, through the shared core in the worker
 * (crates/socialhub-client-core/src/stickers.rs): packs and stickers are end-to-end encrypted
 * owner records and owner-only objects; the core encrypts, uploads, syncs and decrypts.
 */
import { core, session } from "./real";
import type { OwnPack, OwnSticker, StickerLimits, StickerStore, TelegramSet } from "../sticker-library";
import type { PreparedPart } from "../sticker-convert";

interface CoreSticker { id: string; pack: string; emoji?: string; format: OwnSticker["format"]; width?: number; height?: number; still?: unknown; anim?: unknown }
interface CorePack { id: string; title: string; source: OwnPack["source"]; share?: boolean; stickers: CoreSticker[] }

const toSticker = (s: CoreSticker): OwnSticker => ({
  id: s.id,
  packId: s.pack,
  emoji: s.emoji ?? "",
  format: s.format,
  width: s.width ?? 512,
  height: s.height ?? 512,
  hasStill: !!s.still,
  hasAnim: !!s.anim,
});
const toPack = (p: CorePack): OwnPack => ({ id: p.id, title: p.title, source: p.source, share: !!p.share, stickers: (p.stickers ?? []).map(toSticker) });

async function base64(blob: Blob) {
  const bytes = new Uint8Array(await blob.arrayBuffer());
  let text = "";
  for (let i = 0; i < bytes.length; i += 0x8000) text += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(text);
}
async function part(prefix: "still" | "anim", p: PreparedPart | undefined) {
  return p ? { [prefix]: await base64(p.blob), [`${prefix}_width`]: p.width, [`${prefix}_height`]: p.height } : {};
}

let limits: StickerLimits | null = null;

/** A received own-pack sticker's part (`main` is the message's `media`). */
export async function chatStickerBytes(chat: string, message: string, part: "main" | "still" | "anim") {
  return new Blob([await core<ArrayBuffer>("chat_sticker", { chat, message, part: part === "main" ? "media" : part })]);
}

export const realStickerStore: StickerStore = {
  canEdit: () => session.phase === "signed_in",
  async limits() {
    if (limits) return limits;
    const config = await core<{ per_pack?: number; packs?: number; telegram_import?: boolean } | null>("sticker_limits").catch(() => null);
    limits = { perPack: config?.per_pack ?? 120, packs: config?.packs ?? 100, telegramImport: config?.telegram_import ?? true };
    return limits;
  },
  async load() {
    const library = await core<{ packs: CorePack[] }>("sticker_library");
    return library.packs.map(toPack);
  },
  async createPack(title, source) {
    return toPack(await core<CorePack>("sticker_pack_create", { title, source: source ?? null }));
  },
  async updatePack(id, changes) {
    await core("sticker_pack_update", { id, changes });
  },
  async reorder(ids) {
    await core("sticker_packs_reorder", { ids });
  },
  async deletePack(id) {
    await core("sticker_pack_delete", { id });
  },
  async addSticker(pack, prepared, emoji) {
    const bytes = await prepared.main.blob.arrayBuffer();
    const args = { pack, emoji, width: prepared.main.width, height: prepared.main.height, ...(await part("still", prepared.still)), ...(await part("anim", prepared.anim)) };
    return toSticker(await core<CoreSticker>("sticker_add", args, bytes));
  },
  async updateSticker(id, changes) {
    await core("sticker_update", { id, ...(changes.emoji !== undefined ? { emoji: changes.emoji } : {}), ...(await part("anim", changes.anim)) });
  },
  async removeSticker(id) {
    await core("sticker_remove", { id });
  },
  async bytes(id, which) {
    const data = await core<ArrayBuffer>("sticker_bytes", { id, part: which });
    return new Blob([data]);
  },
  async telegramSet(link) {
    return core<TelegramSet>("telegram_sticker_set", { link });
  },
  async telegramFile(file) {
    return new Uint8Array(await core<ArrayBuffer>("telegram_sticker_file", { file_id: file.file_id, ticket: file.ticket }));
  },
};
