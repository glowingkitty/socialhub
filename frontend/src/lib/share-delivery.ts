import { fitToPlan } from "./file-limit";
import { backend, REAL_BACKEND } from "./backend";
import { prepareChatFile, type PreparedChatFile } from "./chat-files";
import { adoptLocalChatMedia, isChatMediaFile, localChatMedia, prepareChatMedia, storeDemoChatMedia, type ChatItem } from "./chat-media";
import { demo, saveDemo } from "./demo";
import { makeDocumentPreview } from "./document-preview";
import { appendFixtureMessage } from "./fixture-messages";
import { shareLinkPreview } from "./link-preview";
import { chatShareParts, type IncomingShare } from "./share-intake";
import type { Conversation, LinkPreview } from "./types";

/** Deliver directly to the chosen chat, independently of any open chat or draft. */
export function createShareDelivery(share: IncomingShare) {
  type Part = { id: string; text: string; items?: ChatItem[]; preview?: LinkPreview };
  let prepared: ChatItem[] | undefined;
  const remaining = new Map<string, Part[]>();

  return async (chat: Conversation, message: string, voice: PreparedChatFile | undefined, filesLocked: boolean) => {
    if (!demo.conversations.includes(chat) || chat.archived || chat.request || chat.enrolling || chat.group?.pending) throw new Error("chat_unavailable");
    if (filesLocked && (share.files.length || voice)) throw new Error("guest_text_only");
    const remote = backend().chats;
    if (REAL_BACKEND && !remote) throw new Error("chat_unavailable");

    let parts = remaining.get(chat.id);
    if (!parts) {
      if (!prepared) {
        const files = share.files.map(({ file }) => file);
        const attachments = files.filter((file) => !isChatMediaFile(file)).map(prepareChatFile);
        for (const item of attachments) {
          const preview = await makeDocumentPreview(item.file, item.filename, item.mime, true).catch(() => undefined);
          if (preview) Object.assign(item, preview);
        }
        prepared = await fitToPlan([...await prepareChatMedia(files.filter(isChatMediaFile)), ...attachments]);
      }
      const { text, link } = chatShareParts(share, message, prepared.length > 0);
      parts = [];
      const attachments = prepared.map((item) => ({ ...item, id: crypto.randomUUID() }));
      if (text || attachments.length) parts.push({ id: crypto.randomUUID(), text, items: attachments.length ? attachments : undefined });
      if (link) {
        const preview = link.preview ?? await shareLinkPreview(link.url);
        parts.push({ id: crypto.randomUUID(), text: link.url, preview });
      }
      if (voice) parts.push({ id: crypto.randomUUID(), text: "", items: [{ ...voice, id: crypto.randomUUID() }] });
      remaining.set(chat.id, parts);
    }

    // Keep an acknowledged part out of subsequent retries and reuse the stable message id
    // when the response was lost. Each recipient has its own sequence and message ids.
    while (parts.length) {
      const part = parts[0];
      if (remote) {
        if (part.items) {
          if (!remote.sendMedia) throw new Error("chat_media_unavailable");
          const id = await remote.sendMedia(chat.id, part.text, part.items, () => {}, { messageId: part.id });
          adoptLocalChatMedia(chat.id, id, localChatMedia(part.items));
        } else {
          await remote.send(chat.id, part.text, undefined, undefined, part.preview, undefined, part.id);
        }
      } else {
        const media = part.items ? await storeDemoChatMedia(part.items) : undefined;
        const sent = appendFixtureMessage(chat, part.text, undefined, undefined, undefined, part.preview);
        if (media) sent.media = media;
        saveDemo();
      }
      parts.shift();
    }
  };
}

interface DeliveryRound {
  find: (id: string) => Conversation | undefined;
  /** Whether this device can send there now (backend `chats.ready`); it may take a moment after a load. */
  ready: (chat: Conversation) => Promise<boolean>;
  deliver: (chat: Conversation) => Promise<void>;
  waitMs?: number;
  everyMs?: number;
}
/**
 * Deliver to each chosen chat once. Sharing opens the app anew, so a chat may turn out to be still
 * waiting for this device: the others go first, and it gets a few seconds before it counts as failed.
 * `deliver` keeps its own refusal. Returns the chats that failed, in the chosen order.
 */
export async function deliverToChats(ids: string[], { find, ready, deliver, waitMs = 30_000, everyMs = 2_000 }: DeliveryRound): Promise<string[]> {
  const failed = new Set<string>();
  // Counted from the end of the first round: the others may upload for a while.
  let until: number | undefined;
  let waiting = ids;
  for (;;) {
    const later: string[] = [];
    for (const id of waiting) {
      const chat = find(id);
      if (!chat) { failed.add(id); continue; }
      // Couldn't be asked (offline): the delivery itself decides.
      if (!await ready(chat).catch(() => true)) { later.push(id); continue; }
      try { await deliver(chat); } catch { failed.add(id); }
    }
    if (!later.length) break;
    until ??= Date.now() + waitMs;
    if (Date.now() + everyMs > until) { later.forEach((id) => failed.add(id)); break; }
    await new Promise((resolve) => setTimeout(resolve, everyMs));
    waiting = later;
  }
  return ids.filter((id) => failed.has(id));
}
