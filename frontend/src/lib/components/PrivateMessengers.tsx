import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent, type PointerEvent } from "react";
import { canInviteContact } from "#lib/contact-invite";
import { friendlyError } from "#lib/backend/errors";
import { backend, REAL_BACKEND } from "#lib/backend";
import { demo, draftFromContact, emptyDraft, notify, type ContactDraft } from "#lib/demo";
import { useStore } from "#lib/store";
import {
  linkedProfileId, MESSENGER_FIELDS, messengerCaption, messengerEntries, orderEntries, privateRecordFor, profileLinkAccount, withMessenger, withoutMessenger, withReachOrder,
  type MessengerEntry, type MessengerField,
} from "#lib/private-messengers";
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";
import PlatformIcon, { linkText, type IconPlatform } from "./PlatformIcon";
import { t, type PlainMessageKey } from "#lib/i18n";
import type { Person, SavedContact } from "#lib/types";
import "./PrivateMessengers.css";

interface Props {
  /** A SocialHub person: your additions live in your private record linked to their profile. */
  person?: Person;
  /** A saved contact: everything is that contact's own (private) fields. */
  contact?: SavedContact;
  /** What the person shared themselves (shown without a lock). */
  shared?: MessengerEntry[];
  /** The Edit contact form: the same tiles, always editable, working on the form's draft instead of saving. */
  draftEdit?: { draft: ContactDraft; onChange: (update: (draft: ContactDraft) => ContactDraft) => void };
}

/** Refined design: ways to reach someone shown before "+4". */
const REACH_SHOWN = 4;

const icon = ({ field, profilePlatform }: MessengerEntry): IconPlatform =>
  profilePlatform ?? (field === "other" ? "link" : field);
const FIELD_LABELS: Partial<Record<MessengerField, PlainMessageKey>> = {
  phone: "addContact.fieldPhone",
  email: "addContact.fieldEmail",
  other: "addContact.fieldOther",
};
const PLACEHOLDERS: Partial<Record<MessengerField, PlainMessageKey>> = {
  signal: "addContact.placeholderUsernamePhoneLink",
  telegram: "addContact.placeholderUsernamePhoneLink",
  whatsapp: "addContact.placeholderInternationalPhone",
  instagram: "addContact.placeholderUsername",
};
const ERRORS: Record<string, PlainMessageKey> = {
  "Type a value first.": "addContact.errorValueFirst", // i18n-ignore
  "Type a phone number, e.g. +49 151 2345678.": "addContact.errorPhone", // i18n-ignore
  "Type an email address, e.g. name@example.org.": "addContact.errorEmail", // i18n-ignore
  "Paste a link that starts with https://.": "addContact.errorHttps", // i18n-ignore
};
/** A messenger field's name in the UI language (brand names stay). Also for OwnSharedProfile. */
export function messengerFieldLabel(field: MessengerField): string {
  const key = FIELD_LABELS[field];
  return key ? t(key) : MESSENGER_FIELDS.find(({ id }) => id === field)!.label;
}
export function messengerPlaceholder(field: MessengerField): string {
  const key = PLACEHOLDERS[field];
  return key ? t(key) : MESSENGER_FIELDS.find(({ id }) => id === field)!.placeholder;
}
/** The caption under an entry: the profile's platform, a link's host, or the field name. */
export function messengerCaptionText(entry: MessengerEntry): string {
  const caption = messengerCaption(entry);
  if (entry.profilePlatform || (entry.field === "other" && entry.href && caption !== "Link")) return caption; // i18n-ignore
  return caption === "Link" ? t("addContact.platformLink") : messengerFieldLabel(entry.field); // i18n-ignore
}
/** `withMessenger` errors (and the link parser's typing errors) in the UI language. */
export function messengerErrorText(error: string): string {
  const key = ERRORS[error];
  return key ? t(key) : linkText(error);
}
const fieldLabel = messengerFieldLabel;
const openLabel = (entry: MessengerEntry) =>
  entry.field === "phone" ? t("addContact.a11yCall", { value: entry.value }) : entry.field === "email" ? t("addContact.a11yEmail", { value: entry.value })
  : entry.field === "other" && !entry.profilePlatform ? t("addContact.a11yOpen", { value: entry.value }) : t("addContact.a11yOpenOn", { platform: messengerCaptionText(entry), value: entry.value });

export default function PrivateMessengers({ person, contact, shared = [], draftEdit }: Props) {
  useStore();
  const draftRecord = draftEdit ? ({ id: "draft", name: draftEdit.draft.name, email: draftEdit.draft.email ?? "", phone: draftEdit.draft.phone, notes: "", accounts: draftEdit.draft.accounts, messengerOrder: draftEdit.draft.messengerOrder } as SavedContact) : undefined;
  const record = draftRecord ?? contact ?? (person ? privateRecordFor(person.id, demo.contacts) : undefined);
  const name = (contact?.name || person?.name || "").split(" ")[0];
  const own = messengerEntries(record);
  const known = new Set(own.map((entry) => `${entry.field}:${entry.value}`));
  // The owner's order decides which way to reach them "Message" uses first (leftmost).
  const entries = orderEntries([...shared.filter((entry) => !known.has(`${entry.field}:${entry.value}`)), ...own], record?.messengerOrder);
  const imported = !!record && (record.imported ?? (!!record.importSource || !!record.notMet));
  const invites = backend().invites;
  const canInvite = !!contact && canInviteContact(contact);
  const phone = record?.phone?.trim() ?? "";
  // An imported contact's Signal or WhatsApp entry without a link of its own uses their phone number.
  const digits = phone.replace(/[ ().-]/g, "").replace(/^00/, "+");
  const chatFromPhone = (field: string) => !imported || !/^\+[1-9]\d{6,14}$/.test(digits) ? undefined
    : field === "whatsapp" ? `https://wa.me/${digits.slice(1)}` : field === "signal" ? `https://signal.me/#p/${digits}` : undefined;
  const inviteBusy = useRef(false);
  const [options, setOptions] = useState(false);

  async function revokeInvite() {
    if (!contact || !invites?.revokeContact || inviteBusy.current) return;
    inviteBusy.current = true;
    setOptions(false);
    try {
      await invites.revokeContact(contact.id);
      notify(t("invites.revoked"));
    } catch (failure) {
      notify(friendlyError(failure, t("invites.revokeFailed")));
    } finally {
      inviteBusy.current = false;
    }
  }
  const [form, setForm] = useState<{ field: MessengerField; value: string; replacing?: string } | null>(null);
  const [editing, setEditing] = useState(!!draftEdit);
  // Refined design: four ways in sight, the others and the ones to add behind "+4".
  const compact = REFINED && !draftEdit;
  const [expanded, setExpanded] = useState(false);
  const allShown = !compact || expanded || editing || !!form;
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const root = useRef<HTMLElement>(null);
  const press = useRef<{ timer: number; x: number; y: number } | null>(null);
  const swallowClick = useRef(false);
  const dragging = useRef<{ id: string; x: number; y: number; moved: boolean } | null>(null);
  const [drag, setDrag] = useState<{ id: string; dx: number; dy: number } | null>(null);

  // Tap outside the buttons finishes editing.
  useEffect(() => {
    if (!editing || draftEdit) return;
    const outside = (event: globalThis.PointerEvent) => {
      if (!root.current?.contains(event.target as Node)) { setEditing(false); setForm(null); }
    };
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, [editing]);
  useEffect(() => () => window.clearTimeout(press.current?.timer), []);

  function baseDraft(): ContactDraft {
    if (draftEdit) return draftEdit.draft;
    if (record) return draftFromContact(record);
    return { ...emptyDraft(), name: person!.name, accounts: [profileLinkAccount(person!.id)] };
  }
  async function store(draft: ContactDraft) {
    if (draftEdit) { draftEdit.onChange(() => draft); return true; }
    setBusy(true);
    try {
      const empty = !messengerEntries({ accounts: draft.accounts, phone: draft.phone, email: draft.email ?? "" }).length && !draft.meetingPlace;
      // A private record for a SocialHub person that holds nothing any more is removed.
      if (!contact && record && empty) await backend().contacts.remove(record.id);
      else await backend().contacts.save(draft, record?.id);
      return true;
    } catch (failure) {
      notify((failure as Error).message);
      return false;
    } finally {
      setBusy(false);
    }
  }
  async function submit(event?: FormEvent<HTMLFormElement>) {
    event?.preventDefault();
    if (!form || busy) return;
    const next = withMessenger(baseDraft(), form.field, form.value, form.replacing);
    if ("error" in next) {
      setError(messengerErrorText(next.error));
      return;
    }
    if (await store(next)) {
      setForm(null);
      setError("");
      if (!draftEdit) notify(form.field === "phone" ? t("addContact.savedPrivatePhone") : form.field === "email" ? t("addContact.savedPrivateEmail")
        : form.field === "other" ? t("addContact.savedPrivateOther") : t("addContact.savedPrivateAccount", { platform: fieldLabel(form.field) }));
    }
  }
  async function remove(entry: MessengerEntry) {
    if (busy) return;
    if (await store(withoutMessenger(baseDraft(), entry.id)) && !draftEdit) notify(t("addContact.fieldRemoved", { field: fieldLabel(entry.field) }));
  }

  function reorder(from: number, to: number) {
    if (busy || from === to || from < 0 || to < 0 || to >= entries.length) return;
    const next = [...entries];
    next.splice(to, 0, ...next.splice(from, 1));
    void store(withReachOrder(baseDraft(), next));
  }
  const clearPress = () => { window.clearTimeout(press.current?.timer); press.current = null; };
  /** Long press enters edit mode; in edit mode the same buttons are dragged to reorder. */
  function gesture(entry: MessengerEntry) {
    return {
      onPointerDown(event: PointerEvent<HTMLElement>) {
        if (event.pointerType === "mouse" && event.button !== 0) return;
        if (editing) {
          dragging.current = { id: entry.id, x: event.clientX, y: event.clientY, moved: false };
          event.currentTarget.setPointerCapture?.(event.pointerId);
          return;
        }
        swallowClick.current = false;
        clearPress();
        press.current = { x: event.clientX, y: event.clientY, timer: window.setTimeout(() => {
          press.current = null; swallowClick.current = true; setError(""); setForm(null); setEditing(true);
        }, 450) };
      },
      onPointerMove(event: PointerEvent<HTMLElement>) {
        if (press.current && Math.hypot(event.clientX - press.current.x, event.clientY - press.current.y) > 10) clearPress();
        const current = dragging.current;
        if (!current) return;
        const dx = event.clientX - current.x, dy = event.clientY - current.y;
        if (Math.hypot(dx, dy) > 6) current.moved = true;
        if (current.moved) setDrag({ id: current.id, dx, dy });
      },
      onPointerUp(event: PointerEvent<HTMLElement>) {
        // A long press or drag swallows only the click that ends it (the tile may have changed meanwhile).
        window.setTimeout(() => { swallowClick.current = false; }, 0);
        clearPress();
        const current = dragging.current;
        dragging.current = null;
        setDrag(null);
        if (!current?.moved) return;
        swallowClick.current = true;
        const items = [...(root.current?.querySelectorAll<HTMLElement>("li[data-entry]") ?? [])];
        let target = -1, best = Infinity;
        items.forEach((item, index) => {
          const box = item.getBoundingClientRect();
          const distance = Math.hypot(event.clientX - (box.left + box.width / 2), event.clientY - (box.top + box.height / 2));
          if (distance < best) { best = distance; target = index; }
        });
        reorder(entries.findIndex(({ id }) => id === current.id), target);
      },
      onPointerCancel() { clearPress(); dragging.current = null; setDrag(null); },
      onClickCapture(event: { preventDefault(): void; stopPropagation(): void }) {
        if (!swallowClick.current) return;
        swallowClick.current = false;
        event.preventDefault();
        event.stopPropagation();
      },
      onContextMenu(event: { preventDefault(): void }) { event.preventDefault(); clearPress(); if (!editing) { setForm(null); setEditing(true); } },
      onKeyDown(event: KeyboardEvent<HTMLElement>) {
        if (!editing || (event.key !== "ArrowLeft" && event.key !== "ArrowRight")) return;
        event.preventDefault();
        const index = entries.findIndex(({ id }) => id === entry.id);
        reorder(index, index + (event.key === "ArrowRight" ? 1 : -1));
      },
    };
  }

  async function copySignalUsername(value: string) {
    try {
      await navigator.clipboard.writeText(value);
      notify(t("addContact.signalUsernameCopied"));
    } catch {
      notify(t("addContact.signalUsernameCopyFailed"));
    }
  }

  const Editor = (draftEdit ? "div" : "form") as "form"; // a form inside the contact form would nest forms
  const caption = (entry: MessengerEntry) => <small data-component="PrivateMessengers">{messengerCaptionText(entry)}</small>;
  const present = (field: MessengerField) => entries.some((entry) => field === "other" ? entry.field === "other" && !entry.profilePlatform : (entry.profilePlatform ?? entry.field) === field);
  const missing = MESSENGER_FIELDS.map(({ id }) => id).filter((id) => !present(id));
  const suggest = (field: MessengerField) => {
    setError("");
    setForm(form && !form.replacing && form.field === field ? null : { field, value: (field === "whatsapp" || field === "signal" || field === "telegram") && phone ? phone : "" });
  };
  const rowRef = useRef<HTMLUListElement>(null);
  const fieldRef = useRef<HTMLInputElement>(null);
  // Focus the inline editor without moving the page (the row stays where it is, below the tabs).
  // The profile header's "No phone number – add one" opens the inline editor for Phone.
  useEffect(() => {
    const open = (event: Event) => {
      const detail = (event as CustomEvent<{ id: string; field: MessengerField }>).detail;
      if (draftEdit || detail.id !== record?.id) return;
      setError(""); setEditing(true); setForm({ field: detail.field, value: "" });
    };
    window.addEventListener("reach-add", open);
    return () => window.removeEventListener("reach-add", open);
  }, [record?.id, draftEdit]);
  useEffect(() => { if (form) fieldRef.current?.focus({ preventScroll: true }); }, [form?.field, form?.replacing]);
  return (
    <section ref={root} className="about-messengers reach-tiles" aria-label={name ? t("addContact.waysToReach", { name }) : t("addContact.waysToReachThem")} data-editing={editing || undefined} data-form={draftEdit ? "" : undefined} data-compact={compact || undefined} data-component="PrivateMessengers">
      <ul ref={rowRef} className="messenger-circles" data-component="PrivateMessengers">
        {(allShown ? entries : entries.slice(0, REACH_SHOWN)).map((entry, index) => {
          const mine = !entry.shared;
          const href = entry.href ?? chatFromPhone(entry.field);
          const tile = (
            <>
              <PlatformIcon platform={icon(entry)} tone="accent" size={24} />
              {caption(entry)}
            </>
          );
          const common = { className: "messenger-tile", "data-component": "PrivateMessengers", ...gesture(entry) };
          const dragLabel = t("people.reachDragLabel", { field: fieldLabel(entry.field), value: entry.value });
          return (
            <li key={entry.id} data-entry={entry.id} data-field={entry.field} data-position={index + 1} data-private={mine || undefined} data-dragging={drag?.id === entry.id || undefined}
              style={drag?.id === entry.id ? { transform: `translate(${drag.dx}px, ${drag.dy}px)`, zIndex: 3 } : undefined} data-component="PrivateMessengers">
              {editing && mine ? (
                <button type="button" {...common} aria-label={dragLabel}
                  onClick={() => { setError(""); setForm({ field: entry.field, value: entry.profilePlatform || entry.field === "signal" ? entry.href ?? entry.value : entry.value, replacing: entry.id }); }}>
                  {tile}
                </button>
              ) : editing ? (
                <span {...common} role="group" tabIndex={0} aria-label={dragLabel}>{tile}</span>
              ) : href ? (
                <a {...common} href={href} target={href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer" draggable={false}
                  aria-label={openLabel(entry)} title={entry.value}>
                  {tile}
                </a>
              ) : entry.field === "signal" ? (
                <button type="button" {...common} aria-label={t("addContact.a11yCopySignal", { value: entry.value })}
                  title={entry.value} onClick={() => void copySignalUsername(entry.value)}>
                  {tile}
                </button>
              ) : (
                <span {...common} role="img" aria-label={t("addContact.a11yFieldValue", { field: fieldLabel(entry.field), value: entry.value })} title={linkText(entry.note) ?? entry.value}>
                  {tile}
                </span>
              )}
              {editing && mine ? (
                <button type="button" className="remove-badge" aria-label={t("addContact.a11yRemoveField", { field: fieldLabel(entry.field), value: entry.value })}
                  disabled={busy} onClick={() => void remove(entry)} data-component="PrivateMessengers">×</button>
              ) : null}
            </li>
          );
        })}
        {compact ? <li className="reach-toggle" key="toggle" data-component="PrivateMessengers">
          <button type="button" aria-expanded={allShown} aria-label={allShown ? t("people.reachLess") : entries.length > REACH_SHOWN ? t("people.reachMore", { count: entries.length - REACH_SHOWN }) : t("people.reachEditLabel")}
            onClick={() => { setExpanded(!allShown); setEditing(false); setForm(null); }}>{allShown ? <Lucide name="chevron-up" size={26} /> : entries.length > REACH_SHOWN ? ["+", entries.length - REACH_SHOWN].join("") : <Lucide name="plus" size={26} />}</button>
        </li> : null}
        {(allShown ? missing : []).map((field) => (
          <li key={`add-${field}`} data-suggest={field} data-component="PrivateMessengers">
            <button type="button" className="messenger-tile suggest-tile" aria-label={t("people.reachAddLabel", { platform: fieldLabel(field) })}
              aria-expanded={!!form && !form.replacing && form.field === field} onClick={() => suggest(field)} data-component="PrivateMessengers">
              <span className="suggest-glyph" data-component="PrivateMessengers">
                <PlatformIcon platform={field === "other" ? "link" : field} tone="accent" size={24} />
                <span className="suggest-plus" aria-hidden="true" data-component="PrivateMessengers">+</span>
              </span>
              <small data-component="PrivateMessengers">{fieldLabel(field)}</small>
            </button>
          </li>
        ))}
      </ul>
      {editing ? (
        <div className="reorder-hint" data-component="PrivateMessengers">
          <p data-component="PrivateMessengers">{t("people.reachReorderHint")}</p>
          {draftEdit ? null : <button type="button" className="done-button" onClick={() => { setEditing(false); setForm(null); }} data-component="PrivateMessengers">{t("common.done")}</button>}
        </div>
      ) : null}
      {canInvite && invites?.revokeContact ? (
        <div className="contact-invite-options">
          <button type="button" className="edit-toggle" data-component="PrivateMessengers" aria-label={t("invites.options")} aria-expanded={options}
            onClick={() => setOptions(!options)}>…</button>
          {options ? <button type="button" className="edit-toggle" data-component="PrivateMessengers" onClick={() => void revokeInvite()}>{t("invites.revoke")}</button> : null}
        </div>
      ) : null}
      {form ? (
        <Editor className="private-form" onSubmit={(event: FormEvent<HTMLFormElement>) => void submit(event)} data-component="PrivateMessengers">
          <label data-component="PrivateMessengers">
            <span>{fieldLabel(form.field)}</span>
            <input ref={fieldRef} value={form.value} autoComplete="off" inputMode={form.field === "phone" || form.field === "whatsapp" ? "tel" : form.field === "email" ? "email" : form.field === "other" ? "url" : "text"} type={form.field === "email" ? "email" : "text"}
              placeholder={messengerPlaceholder(form.field)}
              aria-invalid={!!error || undefined} aria-describedby={error ? "private-messenger-error" : undefined}
              onChange={(event) => { setError(""); setForm({ ...form, value: event.target.value }); }}
              onKeyDown={draftEdit ? (event) => { if (event.key === "Enter") { event.preventDefault(); void submit(); } } : undefined} />
          </label>
          {error ? <p id="private-messenger-error" role="alert" className="private-error" data-component="PrivateMessengers">{error}</p> : null}
          <div className="private-form-actions" data-component="PrivateMessengers">
            <button type="button" className="button" onClick={() => { setForm(null); setError(""); }}>{t("common.cancel")}</button>
            <button type={draftEdit ? "button" : "submit"} className="button primary" disabled={busy} onClick={draftEdit ? () => void submit() : undefined}>{t("common.save")}</button>
          </div>
        </Editor>
      ) : null}
    </section>
  );
}
