import { readAddressBook } from "#lib/signal-import/address-book";
import PersonIcon from "./PersonIcon";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { siInstagram } from "simple-icons";
import { createImportWorker } from "#lib/signal-import/worker";
import telegramSample from "#lib/signal-import/telegram-sample.json?raw";
import signalSample from "#lib/signal-import/sample.jsonl?raw";
import type { ImportContact, ImportOutcome, ImportResult, ImportSource, ImportWorkerMessage, Match } from "#lib/signal-import/types";
import { initials } from "#lib/contact-cards";
import PlatformIcon from "./PlatformIcon";
import ProfileScreenshotImport from "./ProfileScreenshotImport";
import "./SignalImport.css";
import { t, tRich, type PlainMessageKey } from "#lib/i18n";

/** Known English error texts of the offline importer (Rust core, worker) → their messages. */
const IMPORT_ERRORS: Record<string, PlainMessageKey> = {
  "Could not read the contact export.": "addContact.importReadFailed", // i18n-ignore
  "Export exceeds 512 MiB.": "addContact.importTooLarge", // i18n-ignore
  "No Telegram contacts list found. In Telegram Desktop, select Contacts list and export as JSON.": "addContact.importNoTelegramList", // i18n-ignore
  "This is a Signal export. Choose Signal to import main.jsonl.": "addContact.importIsSignal", // i18n-ignore
  "This is an HTML export. In Telegram Desktop, export again with Contacts list selected and choose JSON, then select result.json.": "addContact.importIsHtml", // i18n-ignore
  "Telegram export exceeds 512 MiB.": "addContact.importTelegramTooLarge", // i18n-ignore
  "Telegram export contains too many contacts.": "addContact.importTelegramTooMany", // i18n-ignore
  "Could not read the Telegram export.": "addContact.importTelegramReadFailed", // i18n-ignore
  "Signal export exceeds 512 MiB.": "addContact.importSignalTooLarge", // i18n-ignore
  "Could not read the Signal export.": "addContact.importSignalReadFailed", // i18n-ignore
  "Could not read contacts.list. Choose result.json exported with Contacts list selected.": "addContact.importContactsListFailed", // i18n-ignore
  "This is a Telegram export. Choose Telegram to import result.json.": "addContact.importIsTelegram", // i18n-ignore
  "Signal export contains too many recipients or chats.": "addContact.importSignalTooMany", // i18n-ignore
  "Choose a Signal export containing recipient or chat records.": "addContact.importSignalNoRecords", // i18n-ignore
};
/** The importer's error in the UI language (unknown texts as they came). */
export function importErrorText(text: string): string {
  const key = IMPORT_ERRORS[text];
  return key ? t(key) : text;
}
const bold = { b: (chunks: ReactNode[]) => <strong>{chunks}</strong> };

export interface SignalImportProps {
  onClose: () => void;
  onSave: (contacts: ImportContact[], countryCode: number) => Promise<ImportOutcome>;
  match: (contact: ImportContact, countryCode: number) => Match;
  initialResult?: ImportResult;
  initialSource?: ImportSource;
  onboarding?: boolean;
}

export function signalDate(value: number | null): string {
  return value === null ? "" : new Date(value).toISOString().slice(0, 10);
}

export default function SignalImport({ onClose, onSave, match, initialResult, initialSource, onboarding }: SignalImportProps) {
  const title = useRef<HTMLHeadingElement>(null);
  const worker = useRef<Worker | null>(null);
  const drag = useRef(0);
  const pendingDrop = useRef(0);
  const file = useRef<HTMLInputElement>(null);
  const folder = useRef<HTMLInputElement>(null);
  const [source, setSource] = useState<ImportSource | "address-book" | undefined>(initialSource);
  const addressBookFile = useRef<HTMLInputElement>(null);
  const [screenshot, setScreenshot] = useState(false);
  const signal = source === "signal";
  const addressBook = source === "address-book";
  const sourceName = addressBook ? t("addContact.addressBook") : signal ? "Signal" : "Telegram";
  const filename = signal ? "main.jsonl" : "result.json";
  const [country, setCountry] = useState("");
  const [result, setResult] = useState(initialResult);
  const [selected, setSelected] = useState(new Set<ImportContact>());
  const [filter, setFilter] = useState("");
  const [progress, setProgress] = useState<number>();
  const [error, setError] = useState("");
  const [dragging, setDragging] = useState(false);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState<ImportOutcome>();
  const alive = useRef(true);
  const code = country.trim();
  const validCode = !code || /^\+?[1-9][0-9]{0,2}$/.test(code);
  const countryCode = code && validCode ? Number(code) : 0;
  const phase = saved ? "done" : result ? "review" : progress !== undefined ? "loading" : source ?? "sources";
  useEffect(() => { title.current?.focus({ preventScroll: true }); }, [phase, screenshot]);
  const matchContact = (contact: ImportContact) => match(contact, countryCode);

  function stop() {
    pendingDrop.current++;
    worker.current?.terminate();
    worker.current = null;
  }

  useEffect(() => {
    alive.current = true;
    return () => {
      alive.current = false;
      stop();
    };
  }, []);

  function reset() {
    stop();
    setResult(undefined);
    setProgress(undefined);
    setSaved(undefined);
    setFilter("");
    setSelected(new Set());
    setError("");
  }

  function start(chosenFile: File | undefined, bundled = false) {
    reset();
    if (!chosenFile || !source || source === "address-book") {
      setError(signal ? t("addContact.importChooseSignalFile") : t("addContact.importChooseTelegramFile"));
      return;
    }
    if (!bundled && !validCode) {
      setError(t("addContact.importCallingCodeInvalid"));
      return;
    }
    setProgress(0);
    let current: Worker;
    try {
      current = createImportWorker();
    } catch {
      setProgress(undefined);
      setError(t("addContact.importStartFailed"));
      return;
    }
    worker.current = current;
    current.onmessage = ({ data }: MessageEvent<ImportWorkerMessage>) => {
      if (worker.current !== current) return;
      if (data.type === "progress") {
        setProgress(data.total ? data.read / data.total : 0);
        return;
      }
      stop();
      setProgress(undefined);
      if (data.type === "error") setError(importErrorText(data.text));
      else setResult(data.result);
    };
    current.onerror = () => {
      if (worker.current !== current) return;
      stop();
      setProgress(undefined);
      setError(t("addContact.importStartFailed"));
    };
    if (bundled) setCountry("");
    current.postMessage({ file: chosenFile, source, countryCode: bundled ? 0 : countryCode });
  }

  const query = filter.trim().toLowerCase();
  const visible = result?.contacts.filter((contact) =>
    contact.name.toLowerCase().includes(query) || contact.phones.some((phone) => phone.includes(query))) ?? [];
  function canSelect(contact: ImportContact) {
    const status = matchContact(contact);
    return status === "new" || status === "add-link";
  }
  const selectable = visible.filter(canSelect);
  const canSave = [...selected].filter(canSelect);
  const all = selectable.length > 0 && selectable.every((contact) => selected.has(contact));

  const review = { new: 0, "add-link": 0, "already-added": 0, conflict: 0 };
  for (const contact of result?.contacts ?? []) review[matchContact(contact)]++;

  async function save() {
    setSaving(true);
    try {
      const added = await onSave(canSave, countryCode);
      if (!alive.current) return;
      reset();
      setSaved(added);
    } catch {
      if (alive.current) setError(t("addContact.importSaveFailed"));
    } finally {
      if (alive.current) setSaving(false);
    }
  }

  if (screenshot) return <ProfileScreenshotImport onboarding={onboarding} onClose={onClose} onBack={() => setScreenshot(false)} />;
  return (
    <section className="signal-import contact-import" aria-labelledby="signal-import-title">
      <header>
        <div>
          {source && <p className="contact-import-source-name">{sourceName}</p>}
          <h1 id="signal-import-title" tabIndex={-1} ref={title}>{saved ? t("addContact.importComplete") : result ? t("addContact.reviewContacts") : source ? t("addContact.importFrom", { source: sourceName }) : t("addContact.addYourPeople")}</h1>
        </div>
        <button type="button" disabled={saving} onClick={() => { reset(); onClose(); }}>{saved ? t("common.done") : onboarding ? t("interests.skipForNow") : t("common.close")}</button>
      </header>
      {!source ? (
        <>
          <p className="contact-import-lead">{t("addContact.importPickSource")}</p>
          <div className="signal-sources">
            <button type="button" onClick={() => setSource("address-book")}>
              <span className="contact-import-address-book"><PersonIcon size={28} /></span>
              <span><strong>{t("addContact.addressBook")}</strong><small>{t("addContact.addressBookHelp")}</small></span>
              <span className="contact-import-chevron" aria-hidden="true">›</span>
            </button>
            <button type="button" aria-label="Signal" onClick={() => setSource("signal")}>{/* i18n-ignore: brand name */}
              <PlatformIcon platform="signal" />
              <span><strong>Signal</strong><small>{t("addContact.importSignalSource")}</small></span>{/* i18n-ignore: brand name */}
              <span className="contact-import-chevron" aria-hidden="true">›</span>
            </button>
            <button type="button" aria-label="Telegram" onClick={() => setSource("telegram")}>{/* i18n-ignore: brand name */}
              <PlatformIcon platform="telegram" />
              <span><strong>Telegram</strong><small>{t("addContact.importTelegramSource")}</small></span>{/* i18n-ignore: brand name */}
              <span className="contact-import-chevron" aria-hidden="true">›</span>
            </button>
            <button type="button" aria-label={t("addContact.importScreenshotTitle")} onClick={() => setScreenshot(true)}>
              <span className="platform-icon" aria-hidden="true">
                <svg viewBox="0 0 46 46" width={46} height={46}>
                  <circle cx="23" cy="23" r="23" fill="#D9D9D9" />
                  <path transform="translate(11 11)" d={siInstagram.path} fill="#161616" />
                </svg>
              </span>
              <span><strong>{t("addContact.importScreenshotTitle")}</strong><small>{t("addContact.importScreenshotSource")}</small></span>
              <span className="contact-import-chevron" aria-hidden="true">›</span>
            </button>
          </div>
          <aside className="contact-import-privacy">
            <strong>{t("addContact.importPrivate")}</strong>
            <p>{t("addContact.importPrivateBody")}</p>
          </aside>
        </>
      ) : saved !== undefined ? (
        <>
          <p className="contact-import-success" role="status">{t(signal && !saved.updated ? "addContact.importDoneAdded" : "addContact.importDoneImported", { count: saved.created + saved.updated })}</p>
          {(!signal || saved.updated > 0) && (
            <p>{t("addContact.importNewCount", { count: saved.created })} · {t("addContact.importAddedToExisting", { count: saved.updated, source: sourceName })}</p>
          )}
        </>
      ) : result ? (
        <>
          <div className="signal-summary" aria-label={t("addContact.a11yImportSummary")}>
            <strong>{t("addContact.importFound", { count: result.counts.contacts })}</strong>
            {"noPhone" in result.counts ? (
              <>
                <p>{t("addContact.importWithNumber", { count: result.counts.contacts })} · {t("addContact.importNoNumber", { count: result.counts.noPhone })} · {t("addContact.importInvalidNumbers", { count: result.counts.invalidPhone })}</p>
                {result.counts.missingName > 0 && <p>{t("addContact.importMissingName", { count: result.counts.missingName })}</p>}
              </>
            ) : (
              <>
                <p>{t("addContact.importRecipients", { records: result.counts.recipients, ignored: result.counts.ignoredRecipients })}</p>
                <p>{t("addContact.importMissingNameOrPhone", { missing: result.counts.missingNameOrPhone, noChat: result.counts.withoutDirectChat })}</p>
                {result.counts.skippedLines > 0 && <p>{t("addContact.importUnreadableLines", { count: result.counts.skippedLines })}</p>}
              </>
            )}
            <p>{t("addContact.importReview", { new: review.new, update: review["add-link"], added: review["already-added"] })}</p>
            {review.conflict > 0 && <p>{t("addContact.importConflicts", { count: review.conflict })}</p>}
          </div>
          {result.contacts.length > 0 && (
            <>
              <input type="search" aria-label={t("addContact.a11ySearchImported")} placeholder={t("addContact.searchNameOrNumber")} value={filter} onChange={(e) => setFilter(e.currentTarget.value)} />
              <label className="signal-select-all">
                <input type="checkbox" checked={all} disabled={!selectable.length || saving} onChange={() => {
                  const next = new Set(selected);
                  for (const contact of selectable) all ? next.delete(contact) : next.add(contact);
                  setSelected(next);
                }} />
                {query ? t("addContact.selectAllMatches") : t("addContact.selectAll")}
              </label>
              <ul className="signal-results" aria-label={t("addContact.a11ySourceContacts", { source: sourceName })}>
                {visible.map((contact) => {
                  const status = matchContact(contact);
                  const added = status === "already-added";
                  const date = "lastContact" in contact ? signalDate(contact.lastContact) : "";
                  const details = [
                    signal && (date ? t("addContact.lastMessage", { date }) : t("addContact.noMessages")),
                    added && t("addContact.alreadyAdded"),
                    status === "conflict" && t("addContact.importConflict"),
                    status === "add-link" && t("addContact.existingAddLink", { source: sourceName }),
                  ].filter(Boolean).join(" · ");
                  return (
                    <li key={contact.phones[0]}>
                      <label>
                        <input type="checkbox" checked={selected.has(contact) || added} disabled={!canSelect(contact) || saving} onChange={(e) => {
                          const next = new Set(selected);
                          if (e.currentTarget.checked) next.add(contact);
                          else next.delete(contact);
                          setSelected(next);
                        }} />
                        <span className="contact-import-avatar" aria-hidden="true">{initials(contact.name)}</span>
                        <span><strong>{contact.name}</strong><span>{contact.phones.join(" · ")}</span>
                          {details && <small>{details}</small>}
                        </span>
                      </label>
                    </li>
                  );
                })}
              </ul>
              {visible.length === 0 && <p>{t("addContact.noMatches")}</p>}
            </>
          )}
          <footer>
            <button type="button" disabled={saving} onClick={reset}>{t("addContact.chooseAnotherFile")}</button>
            <button type="button" className="signal-primary" disabled={!canSave.length || saving} onClick={() => void save()}>
              {t("addContact.importSelected", { count: canSave.length })}
            </button>
          </footer>
        </>
      ) : progress !== undefined ? (
        <div className="signal-progress">
          <label>{t("addContact.readingExport", { source: sourceName })} <progress value={progress} max={1} /></label>
          <button type="button" onClick={reset}>{t("common.cancel")}</button>
        </div>
      ) : addressBook ? (
        <div className="contact-import-guide">
          <button type="button" onClick={() => { reset(); setSource(undefined); }}>{t("common.back")}</button>
          <p>{t("addContact.addressBookHelp")}</p>
          <input ref={addressBookFile} hidden type="file" accept=".vcf,.vcard,text/vcard" onChange={async (event) => {
            const file = event.currentTarget.files?.[0];
            event.currentTarget.value = "";
            if (!file) return;
            reset();
            try {
              if (file.size > 5 * 1024 * 1024) throw new Error();
              const contacts = readAddressBook(await file.text());
              if (!contacts.length) throw new Error();
              setResult({ contacts, counts: { contacts: contacts.length, noPhone: 0, invalidPhone: 0, missingName: 0 } });
            } catch {
              setError(t("addContact.importReadFailed"));
            }
          }} />
          <button type="button" className="button primary" onClick={() => addressBookFile.current?.click()}>{t("addContact.addressBookChoose")}</button>
        </div>
      ) : (
        <>
          <p className="contact-import-lead">{t("addContact.importLocalOnly")}</p>
          {signal ? (
            <p>{tRich("addContact.importSignalHowTo", bold)}</p>
          ) : (
            <>
              <p>{tRich("addContact.importTelegramHowTo", bold)}</p>
              <p>{t("addContact.importTelegramSkipped")}</p>
            </>
          )}
          <label className="signal-country">
            <span>{t("addContact.callingCodeLabel")}</span>
            <input type="tel" placeholder="+49" value={country} onChange={(e) => setCountry(e.currentTarget.value)} />
            <small>{t("addContact.callingCodeHint")}</small>
          </label>
          <div className={dragging ? "signal-drop dragging" : "signal-drop"}
            onDragEnter={(e) => { e.preventDefault(); drag.current++; setDragging(true); }}
            onDragOver={(e) => { e.preventDefault(); e.dataTransfer.dropEffect = "copy"; }}
            onDragLeave={(e) => { e.preventDefault(); if (--drag.current <= 0) setDragging(false); }}
            onDrop={(e) => {
              e.preventDefault();
              drag.current = 0;
              setDragging(false);
              const files = Array.from(e.dataTransfer.files);
              const main = files.find((candidate) => candidate.name.toLowerCase() === filename);
              const entry = e.dataTransfer.items[0]?.webkitGetAsEntry?.();
              if (signal && !main && entry?.isDirectory) {
                reset();
                const current = pendingDrop.current;
                (entry as FileSystemDirectoryEntry).getFile("main.jsonl", {}, (child) => {
                  (child as FileSystemFileEntry).file((source) => {
                    if (pendingDrop.current === current) start(source);
                  }, () => { if (pendingDrop.current === current) start(undefined); });
                }, () => { if (pendingDrop.current === current) start(undefined); });
              } else {
                start(main ?? (files.length === 1 ? files[0] : undefined));
              }
            }}>
            <p>{t("addContact.dropFile", { file: filename })}</p>
            <div>
              <button type="button" className="signal-primary" onClick={() => file.current?.click()}>{t("addContact.chooseFile")}</button>
              {signal && "webkitdirectory" in document.createElement("input") &&
                <button type="button" onClick={() => folder.current?.click()}>{t("addContact.chooseExportFolder")}</button>}
            </div>
          </div>
          <input hidden ref={file} type="file" accept={signal ? ".jsonl,.json,.html,.htm" : ".json,.jsonl,.html,.htm"} onChange={(e) => {
            const source = e.currentTarget.files?.[0];
            e.currentTarget.value = "";
            if (source) start(source);
          }} />
          <input hidden ref={(node) => { folder.current = node; node?.setAttribute("webkitdirectory", ""); }} type="file" onChange={(e) => {
            const files = e.currentTarget.files;
            const source = Array.from(files ?? []).find((candidate) => candidate.webkitRelativePath.split("/").length === 2 && candidate.name === "main.jsonl");
            e.currentTarget.value = "";
            if (files) start(source);
          }} />
          <button type="button" className="signal-sample" onClick={() => start(new File([signal ? signalSample : telegramSample], filename), true)}>{t("addContact.trySample")}</button>
        </>
      )}
      {source && !saving && <button type="button" className="signal-change-source" onClick={() => { reset(); setCountry(""); setSource(undefined); }}>{t("addContact.changeSource")}</button>}
      {error && <p role="alert" className="signal-error">{error}</p>}
    </section>
  );
}
