/**
 * Settings → Storage → Storage in this browser (docs/specs/media-sync.md "5."): the space chat
 * photos use here, per chat (largest first, with file counts), the largest files (thumbnail, chat,
 * size, date), and deleting one file or a whole chat's media (after confirming). Deleting frees
 * space in this browser only. Each list is a row with its size or count that opens in a sheet. Apple: `StorageSettingsView.swift` (the native screen lists every kind of media).
 */
import { useState } from "react";
import Modal from "#lib/Modal";
import { formatBytes } from "#lib/chat-files";
import { t, tRich } from "#lib/i18n";
import { formatDate, locale } from "#lib/i18n/format";
import DownloadedModels from "./DownloadedModels";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSection, SettingsSheetRow, SettingsStatus } from "../SettingsRow";
import "../StorageSettings.css";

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

const files = (n: number) => t("settings.storageFiles", { count: n });
const DAY_FORMAT: Intl.DateTimeFormatOptions = { day: "numeric", month: "short", year: "numeric" };
// English keeps the day-first "6 Dec 2026" it has always shown.
const day = (at: number) => (locale().startsWith("en") ? new Date(at).toLocaleDateString("en-GB", DAY_FORMAT) : formatDate(at, DAY_FORMAT)); // i18n-ignore: date format

export default function StorageSettings({ usage, unavailable, onDeleteFile, onDeleteChat }: StorageSettingsProps) {
  const [confirm, setConfirm] = useState<StorageChat | null>(null);
  const count = usage?.chats.reduce((sum, chat) => sum + chat.files, 0) ?? 0;
  // Owner, 23 Dec 2026: one row per list with its size or count; the lists open in sheets.
  const summary = unavailable ? t("settings.psNone") : !usage ? "…" : usage.chats.length ? formatBytes(usage.total) : t("settings.psNone");
  return (
    <div className="storage-page" data-component="StorageSettings">
      <SettingsSection icon="storage" title={t("settings.storageWebTitle")} testId="storage-browser" more={[
        { label: t("settings.storageWebTitle"), text: t("settings.storageWebNote") },
        { label: t("settings.psStorageDeleting"), text: t("settings.deleteNoteWeb") },
      ]}>
        {unavailable ? <SettingsStatus>{t("settings.storageUnavailable")}</SettingsStatus> : null}
        <SettingsSheetRow icon={<SettingsGlyph name="chat" />} label={t("settings.byChat")} value={summary} heading={t("settings.storageByChat")}
          testId="storage-by-chat-row" disabled={unavailable}>
          {() => !usage ? <p className="note" role="status" data-component="StorageSettings">{t("settings.counting")}</p>
            : !usage.chats.length ? <p className="storage-total" data-component="StorageSettings">{t("settings.storageEmptyWeb")}</p>
            : <>
              <p className="storage-total" data-component="StorageSettings">
                {tRich("settings.storageUsedBy", { count, size: formatBytes(usage.total), b: (c) => <strong data-component="StorageSettings">{c}</strong> })}
              </p>
              <ul className="storage-chats" aria-label={t("settings.storageByChat")} data-component="StorageSettings">
                {usage.chats.map((chat) => (
                  <li key={chat.id} data-chat={chat.id} data-component="StorageSettings">
                    <span className="storage-name" data-component="StorageSettings">
                      <strong data-component="StorageSettings">{chat.title}</strong>
                      <small data-component="StorageSettings">{files(chat.files)} · {formatBytes(chat.bytes)}</small>
                    </span>
                    <button type="button" className="storage-delete" onClick={() => setConfirm(chat)}
                      aria-label={t("settings.deleteChatMediaNamed", { chat: chat.title })} data-component="StorageSettings">{t("settings.deleteChatMedia")}</button>
                  </li>
                ))}
              </ul>
            </>}
        </SettingsSheetRow>
        <SettingsSheetRow icon={<SettingsGlyph name="photo" />} label={t("settings.largestFiles")} testId="storage-largest-row" disabled={unavailable}
          value={unavailable ? t("settings.psNone") : !usage ? "…" : usage.largest.length ? String(usage.largest.length) : t("settings.psNone")}>
          {() => !usage?.largest.length ? <p className="storage-total" data-component="StorageSettings">{usage ? t("settings.storageEmptyWeb") : t("settings.counting")}</p>
            : <ul className="storage-files" aria-label={t("settings.largestFiles")} data-component="StorageSettings">
              {usage.largest.map((file) => (
                <li key={file.id} data-component="StorageSettings">
                  {file.thumb ? <img src={file.thumb} alt="" width={44} height={44} data-component="StorageSettings" />
                    : <span className="storage-thumb" aria-hidden="true" data-component="StorageSettings" />}
                  <span className="storage-name" data-component="StorageSettings">
                    <strong data-component="StorageSettings">{file.chatTitle}</strong>
                    <small data-component="StorageSettings">{formatBytes(file.bytes)} · {day(file.at)}</small>
                  </span>
                  <button type="button" className="storage-delete" onClick={() => onDeleteFile(file)}
                    aria-label={t("settings.deleteFileNamed", { file: file.label, chat: file.chatTitle, size: formatBytes(file.bytes) })} data-component="StorageSettings">{t("common.delete")}</button>
                </li>
              ))}
            </ul>}
        </SettingsSheetRow>
        <DownloadedModels />
      </SettingsSection>
      {confirm ? (
        <Modal className="storage-confirm" aria-labelledby="storage-confirm-title" role="alertdialog" onClose={() => setConfirm(null)} data-component="StorageSettings">
          <h2 id="storage-confirm-title" data-component="StorageSettings">{t("settings.deleteChatTitle")}</h2>
          <p data-component="StorageSettings">
            {t("settings.deleteChatBodyWeb", { files: files(confirm.files), size: formatBytes(confirm.bytes), chat: confirm.title })}
          </p>
          <div className="storage-confirm-actions" data-component="StorageSettings">
            <button type="button" onClick={() => setConfirm(null)} autoFocus data-component="StorageSettings">{t("common.cancel")}</button>
            <button type="button" className="danger" onClick={() => { onDeleteChat(confirm); setConfirm(null); }} data-component="StorageSettings">{t("common.delete")}</button>
          </div>
        </Modal>
      ) : null}
    </div>
  );
}
