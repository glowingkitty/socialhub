import { demo } from "#lib/demo";
import { useEffect, useRef, useState } from "react";
import { t } from "#lib/i18n";
import { collectStorage, deleteLogs, events, logs, record, retention, retentionOptions, setRetention, type LogEntry, type Retention } from "#lib/diagnostics/log";
import "../Diagnostics.css";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsNotice, SettingsRow, SettingsSection, SettingsStatus, SettingsValueRow } from "../SettingsRow";

export interface DiagnosticReport {
  id: string;
  description: string;
  entries: LogEntry[];
  screenshot: string | null;
}

const labels = ["", "Browser / OS", "Network", "Console", "Request", "Sync error", "Call", // i18n-ignore: support log labels
  "WebRTC", "Storage estimate", "Web storage", "IndexedDB", "Cache", "Local model", "Content", // i18n-ignore: support log labels
  "Crash", "Disk", "Apple device / OS", "Build"]; // i18n-ignore: support log labels
const fields = [[], ["browser", "major", "OS", "major"], ["online", "interface"], ["level"], ["endpoint", "status", "ms"],
  ["stage"], ["stage", "state"], ["RTT ms", "sent bytes", "received bytes", "candidate type"],
  ["used bytes", "quota bytes", "persisted", "cookies"], ["area", "keys", "bytes"],
  ["database/store ordinal", "entries", "approximate bytes"], ["cache ordinal", "bytes"],
  ["model", "version", "bytes", "backend", "load ms", "memory bytes", "state"], ["type", "count", "bytes"],
  ["signal", "exception", "termination", "OS major", "frames", "count"], ["area", "files", "bytes"],
  ["platform", "OS major", "OS minor"], ["major", "minor", "patch", "build"]];
const endpoints = ["Other API", "account", "auth", "calls", "chat", "contacts", "devices", "diagnostic-reports", // i18n-ignore: endpoint identifiers
  "directory", "events", "feed", "groups", "login", "media", "notifications", "pairing",
  "passkeys", "people", "posts", "profile", "public", "records", "reminders", "reports", "spaces", "sync"];

function Entries({ entries }: { entries: LogEntry[] }) {
  return entries.length ? <pre className="diagnostic-entries" tabIndex={0}>{entries.map(([time, kind, ...values]) =>
    `${new Date(time).toISOString()}  ${labels[kind]}  ${values.map((value, i) =>
      `${fields[kind][i]}: ${kind === 4 && i === 0 ? endpoints[value] ?? endpoints[0] : value}`).join(" · ")}`).join("\n")}</pre>
    : <p>{t("settings.diagnosticsEmpty")}</p>;
}

export default function ReportProblem({ send }: { send: (report: DiagnosticReport) => Promise<string> }) {
  const [id, setId] = useState(() => crypto.randomUUID());
  const [description, setDescription] = useState("");
  const [screenshot, setScreenshot] = useState<string | null>(null);
  const [entries, setEntries] = useState<LogEntry[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState(false);
  const [imageError, setImageError] = useState(false);
  const [receipt, setReceipt] = useState("");
  const heading = useRef<HTMLHeadingElement>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const reviewing = entries !== null;
  useEffect(() => {
    if (!reviewing) return;
    heading.current?.closest(".settings-menu")?.scrollTo({ top: 0 });
    heading.current?.focus({ preventScroll: true });
  }, [reviewing]);

  async function review() {
    setBusy(true);
    try {
      if (retention()) {
        const totals = Array.from({ length: 5 }, () => ({ count: 0, bytes: 0 }));
        for (const chat of demo.conversations) for (const message of chat.messages) {
          totals[0].count++;
          for (const part of message.media ?? []) {
            const total = totals[["image", "video", "audio", "file"].indexOf(part.kind) + 1];
            total.count++;
            total.bytes += part.size ?? 0;
          }
        }
        totals.forEach(({ count, bytes }, index) => record(events.content, index, count, bytes));
        await collectStorage();
      }
      setEntries(await logs());
    }
    finally { setBusy(false); }
  }

  async function submit() {
    if (!entries || busy) return;
    setBusy(true);
    setFailure(false);
    try { setReceipt(await send({ id, description, entries, screenshot: screenshot?.split(",")[1] ?? null })); }
    catch { setFailure(true); }
    finally { setBusy(false); }
  }

  if (receipt) return <p role="status">{t("settings.diagnosticsReceived", { receipt })}</p>;
  return <div className="diagnostics">
    {entries ? <>
      <h3 ref={heading} tabIndex={-1}>{t("settings.diagnosticsReview")}</h3>
      <p>{t("settings.diagnosticsReviewDisclosure")}</p>
      <p className="diagnostic-description">{description}</p>
      {screenshot && <img className="diagnostic-screenshot" src={screenshot} alt={t("settings.diagnosticsScreenshot")} />}
      <Entries entries={entries} />
      {failure && <p role="alert">{t("settings.diagnosticsFailed")}</p>}
      <div className="diagnostic-actions">
        <button type="button" className="button outline" disabled={busy} onClick={() => { setId(crypto.randomUUID()); setEntries(null); }}>{t("settings.diagnosticsEdit")}</button>
        <button type="button" className="button" disabled={busy} onClick={() => void submit()}>{t("settings.diagnosticsSend")}</button>
      </div>
    </> : <>
      {/* What is and isn't sent stays on the page (docs/specs/settings-design.md). */}
      <SettingsNotice>{t("settings.psDiagnosticsNotice")}</SettingsNotice>
      <label className="diagnostic-field">{t("settings.diagnosticsDescription")}
        <textarea maxLength={2000} rows={4} value={description} onChange={(event) => setDescription(event.currentTarget.value)} />
      </label>
      {/* A row opens the file picker; the real file input stays hidden behind it. */}
      <div className="settings-rows" data-grouped>
        <SettingsRow icon={<SettingsGlyph name="photo" />} label={t("settings.diagnosticsScreenshot")} detail={t("settings.psScreenshotDetail")}
          disabled={busy} testId="diagnostics-screenshot" onClick={() => fileInput.current?.click()} />
      </div>
      <input ref={fileInput} type="file" hidden accept="image/png,image/jpeg" aria-label={t("settings.diagnosticsChooseScreenshot")} onChange={(event) => {
          const file = event.currentTarget.files?.[0];
          event.currentTarget.value = "";
          if (!file) return;
          setScreenshot(null);
          setImageError(false);
          if (!["image/png", "image/jpeg"].includes(file.type) || file.size > 2 * 1024 * 1024) { setImageError(true); return; }
          setBusy(true);
          void createImageBitmap(file).then((image) => {
            try {
              const canvas = document.createElement("canvas");
              const scale = Math.min(1, 1800 / Math.max(image.width, image.height));
              canvas.width = Math.max(1, Math.round(image.width * scale));
              canvas.height = Math.max(1, Math.round(image.height * scale));
              const context = canvas.getContext("2d");
              if (!context) throw new Error("screenshot_decode_failed");
              context.drawImage(image, 0, 0, canvas.width, canvas.height);
              const data = canvas.toDataURL("image/jpeg", 0.85);
              if (data.length > 2 * 1024 * 1024 / 3 * 4) throw new Error("screenshot_too_large");
              setScreenshot(data);
            } finally { image.close(); }
          }).catch(() => setImageError(true)).finally(() => setBusy(false));
        }} />
      {imageError && <p role="alert">{t("settings.diagnosticsInvalidImage")}</p>}
      {screenshot && <>
        <img className="diagnostic-screenshot" src={screenshot} alt={t("settings.diagnosticsScreenshot")} />
        <button type="button" className="button outline" onClick={() => setScreenshot(null)}>{t("settings.diagnosticsRemove")}</button>
      </>}
      <button type="button" className="button" disabled={!description.trim() || busy} onClick={() => void review()}>
        {t("settings.diagnosticsReview")}
      </button>
    </>}
  </div>;
}

export function DiagnosticSettings() {
  const [keep, setKeep] = useState(retention);
  const [show, setShow] = useState<LogEntry[] | null>(null);
  const [status, setStatus] = useState<"deleted" | "error" | null>(null);
  return <div className="diagnostics">
    <SettingsSection icon="pulse" title={t("settings.psDeviceLogs")} testId="diagnostics-logs">
      <SettingsValueRow icon={<SettingsGlyph name="clock" />} label={t("settings.diagnosticsRetention")} testId="diagnostics-retention"
        value={String(keep)} onChange={(next) => {
          const value = Number(next) as Retention;
          void setRetention(value).then(() => { setKeep(value); setShow(null); setStatus(null); }, () => setStatus("error"));
        }}
        options={retentionOptions.map((option) => ({ value: String(option), label: option === 0 ? t("common.off") : t("settings.diagnosticsMinutes", { option }),
          icon: <SettingsGlyph name={option === 0 ? "eyeOff" : "clock"} /> }))} />
      <SettingsRow icon={<SettingsGlyph name="eye" />} label={t("settings.diagnosticsView")} testId="diagnostics-view" onClick={() => void logs().then(setShow)} />
      <SettingsRow icon={<SettingsGlyph name="trash" />} label={t("settings.diagnosticsDelete")} trailing="none" testId="diagnostics-delete"
        onClick={() => void deleteLogs().then(() => { setShow([]); setStatus("deleted"); }, () => setStatus("error"))} />
    </SettingsSection>
    <SettingsStatus alert={status === "error"}>{status ? t(status === "deleted" ? "settings.diagnosticsDeleted" : "settings.diagnosticsStorageFailed") : ""}</SettingsStatus>
    {show && <Entries entries={show} />}
  </div>;
}
