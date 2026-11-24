import { useEffect, useRef, useState } from "react";
import { createImportWorker } from "#lib/signal-import/worker";
import telegramSample from "#lib/signal-import/telegram-sample.json?raw";
import signalSample from "#lib/signal-import/sample.jsonl?raw";
import type { ImportContact, ImportOutcome, ImportResult, ImportSource, ImportWorkerMessage, Match } from "#lib/signal-import/types";
import "./SignalImport.css";

export interface SignalImportProps {
  onClose: () => void;
  onSave: (contacts: ImportContact[], countryCode: number) => Promise<ImportOutcome>;
  match: (contact: ImportContact, countryCode: number) => Match;
  initialResult?: ImportResult;
  initialSource?: ImportSource;
}

export function signalDate(value: number | null): string {
  return value === null ? "" : new Date(value).toISOString().slice(0, 10);
}

export default function SignalImport({ onClose, onSave, match, initialResult, initialSource }: SignalImportProps) {
  const worker = useRef<Worker | null>(null);
  const drag = useRef(0);
  const pendingDrop = useRef(0);
  const file = useRef<HTMLInputElement>(null);
  const folder = useRef<HTMLInputElement>(null);
  const [source, setSource] = useState(initialSource);
  const signal = source === "signal";
  const sourceName = signal ? "Signal" : "Telegram";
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
    if (!chosenFile || !source) {
      setError(signal ? "Choose main.jsonl or an export folder containing it." : "Choose result.json.");
      return;
    }
    if (!bundled && !validCode) {
      setError("Enter a country calling code such as +49, or leave it empty.");
      return;
    }
    setProgress(0);
    let current: Worker;
    try {
      current = createImportWorker();
    } catch {
      setProgress(undefined);
      setError("Could not start the offline importer.");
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
      if (data.type === "error") setError(data.text);
      else setResult(data.result);
    };
    current.onerror = () => {
      if (worker.current !== current) return;
      stop();
      setProgress(undefined);
      setError("Could not start the offline importer.");
    };
    if (bundled) setCountry("");
    current.postMessage({ file: chosenFile, source, countryCode: bundled ? 0 : countryCode });
  }

  const query = filter.trim().toLowerCase();
  const visible = result?.contacts.filter((contact) =>
    contact.name.toLowerCase().includes(query) || contact.phones.some((phone) => phone.includes(query))) ?? [];
  const selectable = visible.filter((contact) => matchContact(contact) !== "already-added");
  const canSave = [...selected].filter((contact) => matchContact(contact) !== "already-added");
  const all = selectable.length > 0 && selectable.every((contact) => selected.has(contact));

  const review = { new: 0, "add-link": 0, "already-added": 0 };
  for (const contact of result?.contacts ?? []) review[matchContact(contact)]++;

  async function save() {
    setSaving(true);
    try {
      const added = await onSave(canSave, countryCode);
      if (!alive.current) return;
      reset();
      setSaved(added);
    } catch {
      if (alive.current) setError("Could not save the selected contacts. Try again.");
    } finally {
      if (alive.current) setSaving(false);
    }
  }

  return (
    <section className="signal-import" aria-labelledby="signal-import-title">
      <header>
        <h1 id="signal-import-title">{source ? `Import from ${sourceName}` : "Import contacts"}</h1>
        <button type="button" disabled={saving} onClick={() => { reset(); onClose(); }}>Close</button>
      </header>
      {!source ? (
        <>
          <p>Choose where to import contacts from.</p>
          <div className="signal-sources">
            <button type="button" onClick={() => setSource("signal")}>Signal</button>
            <button type="button" onClick={() => setSource("telegram")}>Telegram</button>
          </div>
        </>
      ) : saved !== undefined ? (
        <>
          <p role="status">{saved.created + saved.updated} {saved.created + saved.updated === 1 ? "contact" : "contacts"} {signal && !saved.updated ? "added" : "imported"}.</p>
          {(!signal || saved.updated > 0) && (
            <p>{saved.created} new {saved.created === 1 ? "contact" : "contacts"} · Added {sourceName} to {saved.updated} existing {saved.updated === 1 ? "contact" : "contacts"}.</p>
          )}
        </>
      ) : result ? (
        <>
          <div className="signal-summary" aria-label="Import summary">
            <strong>{result.counts.contacts} {result.counts.contacts === 1 ? "contact" : "contacts"} found</strong>
            {"noPhone" in result.counts ? (
              <>
                <p>{result.counts.contacts} {result.counts.contacts === 1 ? "person" : "people"} with a number · {result.counts.noPhone} ignored without a number · {result.counts.invalidPhone} invalid {result.counts.invalidPhone === 1 ? "number" : "numbers"}</p>
                {result.counts.missingName > 0 && <p>{result.counts.missingName} missing a name</p>}
              </>
            ) : (
              <>
                <p>{result.counts.recipients} recipient records · {result.counts.ignoredRecipients} ignored</p>
                <p>{result.counts.missingNameOrPhone} missing a name or valid phone · {result.counts.withoutDirectChat} without a direct chat</p>
                {result.counts.skippedLines > 0 && <p>{result.counts.skippedLines} unreadable lines</p>}
              </>
            )}
            <p>{review.new} new · {review["add-link"]} existing to update · {review["already-added"]} already added</p>
          </div>
          {result.contacts.length > 0 && (
            <>
              <input type="search" aria-label="Search imported contacts" placeholder="Search name or number" value={filter} onChange={(e) => setFilter(e.currentTarget.value)} />
              <label className="signal-select-all">
                <input type="checkbox" checked={all} disabled={!selectable.length || saving} onChange={() => {
                  const next = new Set(selected);
                  for (const contact of selectable) all ? next.delete(contact) : next.add(contact);
                  setSelected(next);
                }} />
                Select all{query ? " matches" : ""}
              </label>
              <ul className="signal-results" aria-label={`${sourceName} contacts`}>
                {visible.map((contact) => {
                  const status = matchContact(contact);
                  const added = status === "already-added";
                  const date = "lastContact" in contact ? signalDate(contact.lastContact) : "";
                  const details = [
                    signal && (date ? `Last message ${date}` : "No messages"),
                    added && "Already added",
                    status === "add-link" && `Existing contact · Add ${sourceName} link`,
                  ].filter(Boolean).join(" · ");
                  return (
                    <li key={contact.phones[0]}>
                      <label>
                        <input type="checkbox" checked={selected.has(contact) || added} disabled={added || saving} onChange={(e) => {
                          const next = new Set(selected);
                          if (e.currentTarget.checked) next.add(contact);
                          else next.delete(contact);
                          setSelected(next);
                        }} />
                        <span><strong>{contact.name}</strong><span>{contact.phones.join(" · ")}</span>
                          {details && <small>{details}</small>}
                        </span>
                      </label>
                    </li>
                  );
                })}
              </ul>
              {visible.length === 0 && <p>No contacts match your search.</p>}
            </>
          )}
          <footer>
            <button type="button" disabled={saving} onClick={reset}>Choose another file</button>
            <button type="button" className="signal-primary" disabled={!canSave.length || saving} onClick={() => void save()}>
              Import selected ({canSave.length})
            </button>
          </footer>
        </>
      ) : progress !== undefined ? (
        <div className="signal-progress">
          <label>Reading {sourceName} export <progress value={progress} max={1} /></label>
          <button type="button" onClick={reset}>Cancel</button>
        </div>
      ) : (
        <>
          <p>Processed only on this device. Nothing is uploaded.</p>
          {signal ? (
            <p>In Signal, open <strong>Settings → Chats → Export chat history</strong> where available. Select <strong>main.jsonl</strong> or its export folder. Selected contacts keep their names, phone numbers and last-contact dates.</p>
          ) : (
            <>
              <p>On a computer, open <strong>Telegram Desktop → Settings → Advanced → Export Telegram data</strong>. Tick only <strong>Contacts list</strong>, choose <strong>JSON</strong> and select the exported <strong>result.json</strong>.</p>
              <p>Contacts without a phone number are skipped. A phone-number link opens a chat only if the person has Telegram and allows being found by number.</p>
            </>
          )}
          <label className="signal-country">
            <span>Calling code for national numbers (optional)</span>
            <input type="tel" placeholder="+49" value={country} onChange={(e) => setCountry(e.currentTarget.value)} />
            <small>With a calling code, numbers without + or 00 are treated as national.</small>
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
            <p>Drop {filename} here</p>
            <div>
              <button type="button" className="signal-primary" onClick={() => file.current?.click()}>Choose file</button>
              {signal && "webkitdirectory" in document.createElement("input") &&
                <button type="button" onClick={() => folder.current?.click()}>Choose export folder</button>}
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
          <button type="button" className="signal-sample" onClick={() => start(new File([signal ? signalSample : telegramSample], filename), true)}>Try with a sample file</button>
        </>
      )}
      {source && !saving && <button type="button" className="signal-change-source" onClick={() => { reset(); setCountry(""); setSource(undefined); }}>Change source</button>}
      {error && <p role="alert" className="signal-error">{error}</p>}
    </section>
  );
}
