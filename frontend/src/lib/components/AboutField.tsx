/**
 * One field of your own About me, edited in place (owner request, 5 Dec 2026): it shows the
 * value (or a placeholder when empty); a tap turns it into an input with the same text. Leaving
 * the field saves it, as does the ✓ button or Enter (single line) / ⌘/Ctrl+Enter (multi-line);
 * Esc or Cancel restores it. "✓ Saved" confirms the save. Native: AboutFieldView.swift.
 */
import { useEffect, useId, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { friendlyError } from "#lib/backend/errors";
import { t } from "#lib/i18n";
import { searchCities, type CityOption } from "#lib/places";
import "./AboutField.css";

interface Props {
  /** Who sees it, e.g. "People you've met" or "Everyone". */
  label: string;
  /** A small icon before the label (lock or globe). */
  icon?: ReactNode;
  value: string;
  placeholder: string;
  maxLength: number;
  multiline?: boolean;
  /** City search with suggestions. */
  city?: boolean;
  /** Saves; throws with a user-facing message (or a server code) when it can't. */
  onSave: (value: string, picked?: CityOption) => Promise<void>;
  /** Tests and the header's name tap focus it from outside. */
  testId?: string;
  editRef?: (start: () => void) => void;
  hint?: string;
  /** Compact: the label is only for screen readers (the section heading says what it is). */
  hideLabel?: boolean;
}

export default function AboutField({ label, icon, value, placeholder, maxLength, multiline, city, onSave, testId, editRef, hint, hideLabel }: Props) {
  const id = useId();
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState(value);
  const [status, setStatus] = useState<"" | "saving" | "saved">("");
  const [error, setError] = useState("");
  const [options, setOptions] = useState<CityOption[]>([]);
  const cancelling = useRef(false);
  const saving = useRef(false);
  const input = useRef<HTMLTextAreaElement & HTMLInputElement>(null);
  /** Something was typed since editing began. */
  const typed = useRef(false);
  // The value may arrive after the field was opened (the private profile loads and decrypts late):
  // an untouched field follows it, so leaving the field never saves the old or empty text over it.
  useEffect(() => { if (!editing || !typed.current) setDraft(value); }, [value, editing]);
  const start = () => {
    typed.current = false;
    setDraft(value);
    setError("");
    setStatus("");
    setEditing(true);
  };
  useEffect(() => { editRef?.(start); });
  useEffect(() => {
    if (!editing) return;
    const node = input.current;
    node?.focus();
    node?.setSelectionRange(node.value.length, node.value.length);
  }, [editing]);
  // City suggestions while typing.
  useEffect(() => {
    const text = draft.trim();
    if (!city || !editing || text.length < 2 || text === value) {
      setOptions([]);
      return;
    }
    const abort = new AbortController();
    const timer = setTimeout(() => {
      searchCities(text, abort.signal).then(setOptions).catch(() => !abort.signal.aborted && setOptions([]));
    }, 300);
    return () => { clearTimeout(timer); abort.abort(); };
  }, [city, draft, editing, value]);

  async function save(text = draft, picked?: CityOption) {
    if (saving.current) return;
    const next = text.replace(/[ \t]+$/gm, "").trim();
    if (!typed.current || next === value.trim()) {
      setEditing(false);
      return;
    }
    saving.current = true;
    setStatus("saving");
    setError("");
    try {
      await onSave(next, picked ?? options.find((option) => option.label === next));
      setEditing(false);
      setStatus("saved");
    } catch (failure) {
      setStatus("");
      const message = friendlyError(failure, "");
      setError(message || (failure instanceof Error && !/^\d{3}:|_/.test(failure.message) ? failure.message : t("story.saveFailed")));
    } finally {
      saving.current = false;
    }
  }
  function cancel() {
    cancelling.current = true;
    setDraft(value);
    setError("");
    setEditing(false);
  }
  function onKey(event: KeyboardEvent) {
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      cancel();
    } else if (event.key === "Enter" && (!multiline || event.metaKey || event.ctrlKey)) {
      event.preventDefault();
      void save();
    }
  }
  const Field = multiline ? "textarea" : "input";
  return (
    <div className={["about-field", editing ? "editing" : "", multiline ? "multiline" : ""].filter(Boolean).join(" ")} data-testid={testId} data-component="AboutField">
      <span className={hideLabel ? "sr-only" : "about-field-label"} id={`${id}-label`} data-component="AboutField">{hideLabel ? null : icon}{label}</span>
      {editing ? (
        <>
          <Field ref={input} aria-labelledby={`${id}-label`} value={draft} maxLength={maxLength} placeholder={placeholder}
            rows={multiline ? 4 : undefined} list={city ? `${id}-cities` : undefined} autoComplete="off"
            aria-invalid={!!error || undefined} aria-describedby={`${id}-count`}
            onChange={(event) => { typed.current = true; setDraft(event.currentTarget.value); setError(""); }}
            onKeyDown={onKey}
            onBlur={(event) => {
              // Tapping Cancel or ✓ handles itself; anything else saves what was typed.
              const to = event.relatedTarget as HTMLElement | null;
              if (to?.closest?.(`[data-about-actions="${id}"]`)) return;
              if (cancelling.current) { cancelling.current = false; return; }
              void save();
            }}
            data-component="AboutField" />
          {city ? (
            <datalist id={`${id}-cities`}>{options.map((option) => <option key={option.label} value={option.label} />)}</datalist>
          ) : null}
          <div className="about-field-actions" data-about-actions={id} data-component="AboutField">
            <span id={`${id}-count`} className="about-field-count" aria-live="off" data-component="AboutField">{draft.length}/{maxLength}</span>
            <button type="button" className="about-field-cancel" onMouseDown={() => { cancelling.current = true; }} onClick={cancel} data-component="AboutField">{t("common.cancel")}</button>
            <button type="button" className="about-field-save" aria-label={t("story.a11ySaveField", { label })} disabled={status === "saving"} onClick={() => void save()} data-component="AboutField">
              <Check /> {status === "saving" ? t("story.saving") : t("common.save")}
            </button>
          </div>
        </>
      ) : (
        <button type="button" className={["about-field-value", value ? "" : "empty"].filter(Boolean).join(" ")} aria-describedby={`${id}-label`}
          aria-label={value ? t("story.a11yFieldValue", { label, value }) : t("story.a11yFieldEmpty", { placeholder: placeholder ?? "", label })} onClick={start} data-component="AboutField">
          {value || placeholder}
        </button>
      )}
      {hint && !editing ? <small className="about-field-hint" data-component="AboutField">{hint}</small> : null}
      <p className="about-field-status" role={error ? "alert" : "status"} data-component="AboutField">
        {error ? error : status === "saved" ? <><Check /> {t("story.saved")}</> : null}
      </p>
    </div>
  );
}

function Check() {
  return (
    <svg className="about-check" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">
      <path d="M3 8.5l3 3 7-7" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

/** "People you've met" and "Everyone" markers. */
export function LockIcon() {
  return (
    <svg className="about-icon" viewBox="0 0 16 16" width="12" height="12" aria-hidden="true">
      <rect x="3" y="7" width="10" height="7" rx="1.5" fill="currentColor" />
      <path d="M5 7V5a3 3 0 0 1 6 0v2" fill="none" stroke="currentColor" strokeWidth="1.6" />
    </svg>
  );
}
export function GlobeIcon() {
  return (
    <svg className="about-icon" viewBox="0 0 16 16" width="12" height="12" aria-hidden="true">
      <circle cx="8" cy="8" r="6.2" fill="none" stroke="currentColor" strokeWidth="1.5" />
      <path d="M1.8 8h12.4M8 1.8c2 2 2 10.4 0 12.4M8 1.8c-2 2-2 10.4 0 12.4" fill="none" stroke="currentColor" strokeWidth="1.2" />
    </svg>
  );
}
