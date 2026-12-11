/**
 * Settings → Storage & data (docs/specs/media-sync.md "5." and "6."): chat history backups and
 * transfers (docs/specs/chat-history.md), the auto-download switches
 * and what this browser keeps, read from the encrypted media store (`media-store.ts`). Deleting
 * only removes this browser's copies; the bubbles then load from the server again while it still
 * has the file. Apple: `StorageSettingsView.swift`.
 */
import { useEffect, useState } from "react";
import { useStore } from "#lib/store";
import { demo } from "#lib/demo";
import { forgetStoredMedia } from "#lib/chat-media";
import { ensureMediaDemo } from "#lib/demo-media-sync";
import { deleteStoredChat, deleteStoredItem, getMedia, mediaStoreAvailable, mediaUsage, onMediaStoreChange } from "#lib/media-store";
import { effectiveSettings, loadAutoDownloadDefaults, mediaDemo, setAutoDownload } from "#lib/media-sync";
import { backend } from "#lib/backend";
import AutoDownloadSettings from "./AutoDownloadSettings";
import ChatHistorySettings from "./ChatHistorySettings";
import StorageSettings, { type StorageView } from "./StorageSettings";

const LARGEST = 10;
const chatTitle = (id: string) => demo.conversations.find((chat) => chat.id === id)?.title ?? "Earlier chat";

export default function StorageAndData() {
  useStore();
  const [usage, setUsage] = useState<StorageView | null>(null);
  useEffect(() => {
    loadAutoDownloadDefaults();
    let alive = true;
    let urls: string[] = [];
    async function load() {
      if (mediaDemo()) await ensureMediaDemo();
      const counted = await mediaUsage();
      const largest = counted.items.slice(0, LARGEST);
      const thumbs = await Promise.all(largest.map(async (item) => {
        const blob = await getMedia(item.chat, item.message, item.index, "thumb");
        return blob ? URL.createObjectURL(blob) : undefined;
      }));
      if (!alive) { thumbs.forEach((url) => url && URL.revokeObjectURL(url)); return; }
      urls.forEach((url) => URL.revokeObjectURL(url));
      urls = thumbs.filter((url): url is string => !!url);
      setUsage({
        total: counted.total,
        chats: counted.chats.map((chat) => ({ id: chat.chat, title: chatTitle(chat.chat), bytes: chat.bytes, files: chat.files })),
        largest: largest.map((item, i) => ({
          id: `${item.chat}/${item.message}/${item.index}`, chat: item.chat, chatTitle: chatTitle(item.chat),
          bytes: item.bytes, at: item.at, thumb: thumbs[i], label: "photo",
        })),
      });
    }
    void load();
    const stop = onMediaStoreChange(() => void load());
    return () => { alive = false; stop(); urls.forEach((url) => URL.revokeObjectURL(url)); };
  }, []);
  return (
    <>
      <ChatHistorySettings history={backend().history} />
      <AutoDownloadSettings settings={effectiveSettings()} onChange={setAutoDownload} />
      <StorageSettings usage={usage} unavailable={!mediaStoreAvailable()}
        onDeleteFile={(file) => {
          const [chat, message, index] = [file.chat, file.id.split("/")[1], Number(file.id.split("/")[2])];
          void deleteStoredItem(chat, message, index).then(() => forgetStoredMedia(chat, message));
        }}
        onDeleteChat={(chat) => void deleteStoredChat(chat.id).then(() => forgetStoredMedia(chat.id))} />
    </>
  );
}
