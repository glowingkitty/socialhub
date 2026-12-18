import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent, type MouseEvent, type PointerEvent } from "react";
import { openContactChat, copyContactInvite, DEMO_INVITE_LINK } from "#lib/invite";
import { friendlyError } from "#lib/backend/errors";
import { backend, REAL_BACKEND } from "#lib/backend";
import { demo, draftFromContact, emptyDraft, notify, type ContactDraft } from "#lib/demo";
import { useStore } from "#lib/store";
import {
  linkedProfileId, MESSENGER_FIELDS, messengerCaption, messengerEntries, orderEntries, privateRecordFor, profileLinkAccount, withMessenger, withoutMessenger, withReachOrder,
  type MessengerEntry, type MessengerField,
} from "#lib/private-messengers";
import { CatchUpNever } from "./CatchUpSettings";
import { contactKey } from "#lib/catch-up";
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
}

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

export default function PrivateMessengers({ person, contact, shared = [] }: Props) {
  useStore();
  const record = contact ?? (person ? privateRecordFor(person.id, demo.contacts) : undefined);
  const name = (contact?.name || person?.name || "").split(" ")[0];
  const own = messengerEntries(record);
  const known = new Set(own.map((entry) => `${entry.field}:${entry.value}`));
  // The owner's order decides which way to reach them "Message" uses first (leftmost).
  const entries = orderEntries([...shared.filter((entry) => !known.has(`${entry.field}:${entry.value}`)), ...own], record?.messengerOrder);
  const imported = !!record && (record.imported ?? (!!record.importSource || !!record.notMet));
  const invites = backend().invites;
  const canInvite = !!contact && imported && !linkedProfileId(contact)
    && !contact.accounts?.some((account) => account.kind === "socialhub-peer")
    && (!REAL_BACKEND || !!invites?.available());
  const phone = record?.phone?.trim().replace(/[ ().-]/g, "").replace(/^00/, "+") ?? "";
  const international = /^\+[1-9]\d{6,14}$/.test(phone);
  const extraChats = [
    { field: "whatsapp", href: international ? `https://wa.me/${phone.slice(1)}` : "" },
    { field: "signal", href: international ? `https://signal.me/#p/${phone}` : "" },
    { field: "sms", href: /^\+?\d{5,15}$/.test(phone) ? `sms:${phone}` : "" },
  ] as const;
  const inviteBusy = useRef(false);
  const [options, setOptions] = useState(false);

  function openChat(event: MouseEvent<HTMLAnchorElement>, href: string) {
    if (!canInvite || !contact || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    if (inviteBusy.current) return;
    inviteBusy.current = true;
    const message = (invites?.contactLink?.(contact.id) ?? Promise.resolve(DEMO_INVITE_LINK))
      .then((link) => `${t("invites.messageNoName")} ${link}`);
    const copy = copyContactInvite(message);
    void Promise.allSettled([copy, message]).then(([copied, prepared]) => {
      notify(prepared.status === "rejected" ? t("invites.linkFailed")
        : copied.status === "fulfilled" ? t("invites.copied") : t("invites.copyFailed"));
      openContactChat(href);
    }).finally(() => { inviteBusy.current = false; });
  }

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
  const [editing, setEditing] = useState(false);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const root = useRef<HTMLElement>(null);
  const press = useRef<{ timer: number; x: number; y: number } | null>(null);
  const swallowClick = useRef(false);
  const dragging = useRef<{ id: string; x: number; y: number; moved: boolean } | null>(null);
  const [drag, setDrag] = useState<{ id: string; dx: number; dy: number } | null>(null);

  // Tap outside the buttons finishes editing.
  useEffect(() => {
    if (!editing) return;
    const outside = (event: globalThis.PointerEvent) => {
      if (!root.current?.contains(event.target as Node)) { setEditing(false); setForm(null); }
    };
    document.addEventListener("pointerdown", outside);
    return () => document.removeEventListener("pointerdown", outside);
  }, [editing]);
  useEffect(() => () => window.clearTimeout(press.current?.timer), []);

  function baseDraft(): ContactDraft {
    if (record) return draftFromContact(record);
    return { ...emptyDraft(), name: person!.name, accounts: [profileLinkAccount(person!.id)] };
  }
  async function store(draft: ContactDraft) {
    setBusy(true);
    try {
      const empty = !messengerEntries({ accounts: draft.accounts, phone: draft.phone, email: draft.email ?? "" }).length;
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
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!form || busy) return;
    const next = withMessenger(baseDraft(), form.field, form.value, form.replacing);
    if ("error" in next) {
      setError(messengerErrorText(next.error));
      return;
    }
    if (await store(next)) {
      setForm(null);
      setError("");
      notify(form.field === "phone" ? t("addContact.savedPrivatePhone") : form.field === "email" ? t("addContact.savedPrivateEmail")
        : form.field === "other" ? t("addContact.savedPrivateOther") : t("addContact.savedPrivateAccount", { platform: fieldLabel(form.field) }));
    }
  }
  async function remove(entry: MessengerEntry) {
    if (busy) return;
    if (await store(withoutMessenger(baseDraft(), entry.id))) notify(t("addContact.fieldRemoved", { field: fieldLabel(entry.field) }));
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

  const caption = (entry: MessengerEntry) => <small data-component="PrivateMessengers">{messengerCaptionText(entry)}</small>;
  return (
    <section ref={root} className="about-messengers reach-tiles" aria-label={name ? t("addContact.waysToReach", { name }) : t("addContact.waysToReachThem")} data-editing={editing || undefined} data-component="PrivateMessengers">
      <ul className="messenger-circles" data-component="PrivateMessengers">
        {entries.map((entry, index) => {
          const mine = !entry.shared;
          const href = entry.href ?? (imported ? extraChats.find((target) => target.field === entry.field)?.href : undefined);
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
                  onClick={(entry.field === "whatsapp" || entry.field === "signal") ? (event) => openChat(event, href) : undefined}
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
        {imported && !editing ? extraChats.filter(({ field, href }) =>
          href && !entries.some((entry) => entry.field === field)
        ).map(({ field, href }) => (
          <li key={field} data-field={field} data-private data-component="PrivateMessengers">
            <a href={href} target={href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer" className="messenger-tile" data-component="PrivateMessengers"
              aria-label={field === "sms" ? t("invites.sms") : fieldLabel(field)}
              onClick={(event) => openChat(event, href)}>
              <PlatformIcon platform={field === "sms" ? "phone" : field} tone="accent" size={24} />
              <small data-component="PrivateMessengers">{field === "sms" ? t("invites.sms") : fieldLabel(field)}</small>
            </a>
          </li>
        )) : null}
        <li data-component="PrivateMessengers">
          <button type="button" className="messenger-tile add-tile" aria-label={name ? t("addContact.a11yAddWay", { name }) : t("addContact.a11yAddWayThem")} aria-expanded={!!form && !form.replacing}
            onClick={() => { setError(""); setForm(form && !form.replacing ? null : { field: "signal", value: "" }); }} data-component="PrivateMessengers">
            <span className="add-plus" aria-hidden="true">+</span>
            <small data-component="PrivateMessengers">{t("common.add")}</small>
          </button>
        </li>
      </ul>
      {editing ? (
        <div className="reorder-hint" data-component="PrivateMessengers">
          <p data-component="PrivateMessengers">{t("people.reachReorderHint")}</p>
          <button type="button" className="done-button" onClick={() => { setEditing(false); setForm(null); }} data-component="PrivateMessengers">{t("common.done")}</button>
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
        <form className="private-form" onSubmit={(event) => void submit(event)} data-component="PrivateMessengers">
          <label data-component="PrivateMessengers">
            <span>{t("addContact.fieldType")}</span>
            <select value={form.field} disabled={!!form.replacing}
              onChange={(event) => { setError(""); setForm({ ...form, field: event.target.value as MessengerField }); }}>
              {MESSENGER_FIELDS.map(({ id }) => <option key={id} value={id}>{fieldLabel(id)}</option>)}
            </select>
          </label>
          <label data-component="PrivateMessengers">
            <span>{fieldLabel(form.field)}</span>
            <input value={form.value} autoFocus autoComplete="off" inputMode={form.field === "phone" || form.field === "whatsapp" ? "tel" : form.field === "email" ? "email" : "text"}
              placeholder={messengerPlaceholder(form.field)}
              aria-invalid={!!error || undefined} aria-describedby={error ? "private-messenger-error" : undefined}
              onChange={(event) => { setError(""); setForm({ ...form, value: event.target.value }); }} />
          </label>
          {error ? <p id="private-messenger-error" role="alert" className="private-error" data-component="PrivateMessengers">{error}</p> : null}
          <div className="private-form-actions" data-component="PrivateMessengers">
            <button type="button" className="button" onClick={() => { setForm(null); setError(""); }}>{t("common.cancel")}</button>
            <button type="submit" className="button primary" disabled={busy}>{t("common.save")}</button>
          </div>
        </form>
      ) : null}
      {contact || person ? <CatchUpNever id={contact ? contactKey(contact.id) : person!.id} /> : null}
    </section>
  );
}
