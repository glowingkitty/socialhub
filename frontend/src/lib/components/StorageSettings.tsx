/**
 * Settings → Storage & data → Storage (docs/specs/media-sync.md "5."): the space chat photos use
 * in this browser, per chat (largest first, with file counts), the largest files (thumbnail, chat,
 * size, date), and deleting one file or a whole chat's media. Deleting frees space in this
 * browser only. Apple: `StorageSettingsView.swift` (the native screen lists every kind of media).
 */
import { useState } from "react";
import Modal from "#lib/Modal";
import { formatBytes } from "#lib/chat-files";
import "./StorageSettings.css";

export interface StorageChat { id: string; title: string; bytes: number; files: number }
export interface StorageFile { id: string; chat: string; chatTitle: string; bytes: number; at: number; thumb?: string; label: string }
export interface StorageView { total: number; chats: StorageChat[]; largest: StorageFile[] }
export interface StorageSettingsProps {
  /** null while it is being counted. */
  usage: StorageView | null;
  /** This browser can't keep media (no IndexedDB). */
  unavailable?: boolean;
  onDeleteFile: (file: StorageFile) => void;
  onDeleteChat: (chat: StorageChat) => void;
}

const files = (n: number) => `${n} ${n === 1 ? "file" : "files"}`;
const day = (at: number) => new Date(at).toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" });

export default function StorageSettings({ usage, unavailable, onDeleteFile, onDeleteChat }: StorageSettingsProps) {
  const [confirm, setConfirm] = useState<StorageChat | null>(null);
  return (
    <section className="storage-settings storage" aria-labelledby="storage-title" data-component="StorageSettings">
      <h3 id="storage-title" data-component="StorageSettings">Storage in this browser</h3>
      <p className="note" data-component="StorageSettings">
        Photo previews are kept here, encrypted, so chats open at once. Full-size photos, videos, voice messages and files aren’t kept: they load when you open them.
      </p>
      {unavailable ? (
        <p className="note" role="status" data-component="StorageSettings">This browser doesn’t allow keeping media. Photos load from the server each time.</p>
      ) : !usage ? (
        <p className="note" role="status" data-component="StorageSettings">Counting…</p>
      ) : !usage.chats.length ? (
        <p className="storage-total" data-component="StorageSettings">Nothing kept in this browser yet.</p>
      ) : (
        <>
          <p className="storage-total" data-component="StorageSettings">
            <strong data-component="StorageSettings">{formatBytes(usage.total)}</strong> used by {files(usage.chats.reduce((sum, chat) => sum + chat.files, 0))}
          </p>
          <h4 data-component="StorageSettings">By chat</h4>
          <ul className="storage-chats" aria-label="Storage by chat" data-component="StorageSettings">
            {usage.chats.map((chat) => (
              <li key={chat.id} data-chat={chat.id} data-component="StorageSettings">
                <span className="storage-name" data-component="StorageSettings">
                  <strong data-component="StorageSettings">{chat.title}</strong>
                  <small data-component="StorageSettings">{files(chat.files)} · {formatBytes(chat.bytes)}</small>
                </span>
                <button type="button" className="storage-delete" onClick={() => setConfirm(chat)}
                  aria-label={`Delete media in this chat: ${chat.title}`} data-component="StorageSettings">Delete media in this chat</button>
              </li>
            ))}
          </ul>
          <h4 data-component="StorageSettings">Largest files</h4>
          <ul className="storage-files" aria-label="Largest files" data-component="StorageSettings">
            {usage.largest.map((file) => (
              <li key={file.id} data-component="StorageSettings">
                {file.thumb ? <img src={file.thumb} alt="" width={44} height={44} data-component="StorageSettings" />
                  : <span className="storage-thumb" aria-hidden="true" data-component="StorageSettings" />}
                <span className="storage-name" data-component="StorageSettings">
                  <strong data-component="StorageSettings">{file.chatTitle}</strong>
                  <small data-component="StorageSettings">{formatBytes(file.bytes)} · {day(file.at)}</small>
                </span>
                <button type="button" className="storage-delete" onClick={() => onDeleteFile(file)}
                  aria-label={`Delete ${file.label} from ${file.chatTitle}, ${formatBytes(file.bytes)}`} data-component="StorageSettings">Delete</button>
              </li>
            ))}
          </ul>
        </>
      )}
      <p className="note" data-component="StorageSettings">
        Deleting only frees space in this browser. It never affects other people or your other devices.
      </p>
      {confirm ? (
        <Modal className="storage-confirm" aria-labelledby="storage-confirm-title" role="alertdialog" onClose={() => setConfirm(null)} data-component="StorageSettings">
          <h2 id="storage-confirm-title" data-component="StorageSettings">Delete media in this chat?</h2>
          <p data-component="StorageSettings">
            {files(confirm.files)} ({formatBytes(confirm.bytes)}) from {confirm.title} leave this browser. Messages stay, and other people and your other devices keep their copies.
          </p>
          <div className="storage-confirm-actions" data-component="StorageSettings">
            <button type="button" onClick={() => setConfirm(null)} autoFocus data-component="StorageSettings">Cancel</button>
            <button type="button" className="danger" onClick={() => { onDeleteChat(confirm); setConfirm(null); }} data-component="StorageSettings">Delete</button>
          </div>
        </Modal>
      ) : null}
    </section>
  );
}
