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

  return async (chat: Conversation, message: string, voice: PreparedChatFile | undefined, guest: boolean) => {
    if (!demo.conversations.includes(chat) || chat.archived || chat.request || chat.enrolling || chat.group?.pending) throw new Error("chat_unavailable");
    if (guest && (share.files.length || voice)) throw new Error("guest_text_only");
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
        prepared = [...await prepareChatMedia(files.filter(isChatMediaFile)), ...attachments];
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
