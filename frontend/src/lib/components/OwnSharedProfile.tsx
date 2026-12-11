import { useEffect, useState, type FormEvent } from "react";
import { friendlyError } from "#lib/backend/errors";
import { notify, type ContactDraft } from "#lib/demo";
import { MESSENGER_FIELDS, messengerCaption, messengerEntries, withMessenger, withoutMessenger, type MessengerEntry, type MessengerField } from "#lib/private-messengers";
import type { CoreAccount, PublicLink, SharedProfile } from "#lib/backend/types";
import type { LinkedAccount } from "#lib/types";
import { socialProfilePlatform } from "#lib/contact-links";
import { isPublic, publicLinkOf, type OwnProfileApi } from "#lib/own-profile";
import { ownPublic } from "#lib/public-directory";
import { useStore } from "#lib/store";
import { t } from "#lib/i18n";
import { GlobeIcon } from "./AboutField";
import PlatformIcon, { type IconPlatform } from "./PlatformIcon";
import "./PrivateMessengers.css";

const icon = (field: MessengerField): IconPlatform =>
  field === "other" ? "link" : field;
const fieldLabel = (field: MessengerField) => MESSENGER_FIELDS.find(({ id }) => id === field)!.label;

const toLinked = (accounts: CoreAccount[] = []): LinkedAccount[] => accounts.map((account, index) => ({
  id: account.id ?? `own-${index}`,
  // Bluesky, Mastodon, LinkedIn and TikTok are stored as `link` with their kind (see `toCore`).
  platform: (account.platform === "link" ? socialProfilePlatform(account.kind ?? "") ?? "link" : account.platform) as LinkedAccount["platform"],
  kind: account.kind ?? "", raw: account.raw,
  href: account.href ?? null, label: account.label ?? account.raw, addedAt: "", via: "typed",
  ...(account.handle ? { handle: account.handle } : {}), ...(account.phone ? { phone: account.phone } : {}),
}));
// The core knows only its own platforms (contact_model::validate_account): a Bluesky, Mastodon,
// LinkedIn or TikTok profile is stored as `link` with its kind, like saved contacts.
const toCore = (accounts: LinkedAccount[]): CoreAccount[] => accounts.map(({ platform, kind, raw, href, label, handle, phone }) =>
  Object.fromEntries(Object.entries({ platform: socialProfilePlatform(kind) ? "link" : platform, kind, raw, href: href ?? undefined, label, handle, phone }).filter(([, value]) => value !== undefined)) as unknown as CoreAccount);

/** Links open in a new tab; tel:, mailto: and app links in place. */
const external = (href: string) => /^https?:/i.test(href);

/**
 * Your own ways to reach you, at the top of About me (owner request, 5 Dec 2026): the same
 * circles as on a contact, each opening its link, and "+" to add one. They are end-to-end
 * encrypted in your private profile for people you've met (docs/specs/private-profile.md). The
 * About me audience switch picks the version (owner correction, 5 Dec 2026): for people you've
 * met all of them (a globe marks the public ones), for everyone only the public ones; "+" there
 * adds a public one or shows one you already have, and × hides it from everyone again. With none
 * yet, "+" and a short hint show. Native: PrivateMessengersView.swift (OwnSharedMessengersView).
 */
export default function OwnSharedProfile({ api, everyone = false }: { api: OwnProfileApi; everyone?: boolean }) {
  useStore();
  const [shared, setShared] = useState<SharedProfile | null>(null);
  const [form, setForm] = useState<{ field: MessengerField; value: string; replacing?: string } | null>(null);
  const [editing, setEditing] = useState(false);
  const [error, setError] = useState("");
  const [status, setStatus] = useState("");
  const publicAllowed = !!api.updatePublic;
  const forEveryone = everyone && publicAllowed;
  useEffect(() => { setForm(null); setEditing(false); setStatus(""); setError(""); }, [forEveryone]);

  useEffect(() => {
    let live = true;
    void api.shared().then((value) => live && setShared(value), () => live && setShared({}));
    void api.publicFields?.().then((fields) => { if (live && fields.links) ownPublic.links = fields.links; }, () => {});
    return () => { live = false; };
  }, [api]);

  const loaded = !!shared;
  const draft = (from: SharedProfile): ContactDraft => ({ name: "", phone: from.phone ?? "", email: from.email ?? "", homeCities: [], meetingPlace: null, homeAddress: null, homeCityPoints: {}, accounts: toLinked(from.accounts) });
  const entries: MessengerEntry[] = shared ? messengerEntries({ accounts: toLinked(shared.accounts), phone: shared.phone ?? "", email: shared.email ?? "" }) : [];
  const shown = forEveryone ? entries.filter((entry) => isPublic(entry)) : entries;
  const privateOnly = forEveryone ? entries.filter((entry) => !isPublic(entry)) : [];

  /** Saves the private list, then the public links that still exist (and the one added or changed). */
  async function store(next: (current: ContactDraft) => ContactDraft | { error: string }, publish?: { replacing?: string; on: boolean }) {
    const key = (entry: MessengerEntry) => entry.href || entry.value;
    const before = new Set(entries.map(key));
    const replaced = entries.find((entry) => entry.id === publish?.replacing);
    let problem = "";
    const saved = await api.updateShared((current) => {
      const changed = next(draft(current));
      if ("error" in changed) {
        problem = changed.error;
        return current;
      }
      return { ...current, accounts: toCore(changed.accounts), phone: changed.phone || null, email: changed.email || null };
    });
    if (problem) throw new Error(problem);
    setShared(saved);
    if (!publicAllowed) return;
    const now = messengerEntries({ accounts: toLinked(saved.accounts), phone: saved.phone ?? "", email: saved.email ?? "" });
    // The entry the form saved: new to the list, or the one it replaced (unchanged value).
    const touched = (entry: MessengerEntry) => !!publish && (!before.has(key(entry)) || (!!replaced && key(replaced) === key(entry)));
    const links: PublicLink[] = now.filter((entry) => touched(entry) ? publish!.on : isPublic(entry)).map(publicLinkOf);
    if (JSON.stringify(links) !== JSON.stringify(ownPublic.links)) await api.updatePublic!({ links });
  }
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!form) return;
    setStatus("");
    try {
      const replaced = entries.find((entry) => entry.id === form.replacing);
      await store((current) => withMessenger(current, form.field, form.value, form.replacing),
        { replacing: form.replacing, on: forEveryone || (!!replaced && isPublic(replaced)) });
      setForm(null);
      setError("");
      setStatus(forEveryone ? t("profile.messengerSavedPublic") : t("profile.messengerSavedPrivate"));
    } catch (failure) {
      setError(friendlyError(failure, (failure as Error).message));
    }
  }
  /** Everyone version: show one you already have on your public profile, or hide it again. */
  async function setPublic(entry: MessengerEntry, on: boolean) {
    const link = publicLinkOf(entry);
    const rest = ownPublic.links.filter((existing) => !isPublic(entry, [existing]));
    const links = on ? [...rest, link] : rest;
    try {
      await api.updatePublic!({ links });
      ownPublic.links = links;
      setStatus(on ? t("profile.messengerSavedPublic") : t("profile.messengerHidden", { field: fieldLabel(entry.field) }));
      if (on) setForm(null);
      setError("");
    } catch (failure) {
      setStatus(friendlyError(failure, (failure as Error).message));
    }
  }
  async function remove(entry: MessengerEntry) {
    try {
      await store((current) => withoutMessenger(current, entry.id));
      setStatus(t("profile.messengerRemoved", { field: fieldLabel(entry.field) }));
    } catch (failure) {
      setStatus(friendlyError(failure, (failure as Error).message));
    }
  }

  return (
    <section className="about-messengers own-messengers" aria-label={t("profile.a11yMessengers")} data-component="PrivateMessengers">
      <h2 className="messenger-heading" data-component="PrivateMessengers">{t("profile.messengersHeading")}</h2>
      <ul className="messenger-circles" data-component="PrivateMessengers">
        {shown.map((entry) => {
          const everyone = !forEveryone && publicAllowed && isPublic(entry);
          const name = t(everyone ? "profile.linkNamePublic" : "profile.linkName", { field: fieldLabel(entry.field), value: entry.value });
          return (
            <li key={entry.id} data-field={entry.field} data-public={everyone || undefined} data-component="PrivateMessengers">
              {editing ? (
                <>
                  <button type="button" className="messenger-circle" aria-label={t("profile.a11yEditMessenger", { name })}
                    onClick={() => { setError(""); setForm({ field: entry.field, value: entry.profilePlatform || entry.field === "signal" ? entry.href ?? entry.value : entry.value, replacing: entry.id }); }} data-component="PrivateMessengers">
                    <PlatformIcon platform={icon(entry.field)} />
                  </button>
                  <button type="button" className="remove-badge"
                    aria-label={t(forEveryone ? "profile.a11yHideMessenger" : "profile.a11yRemoveMessenger", { field: fieldLabel(entry.field), value: entry.value })}
                    onClick={() => void (forEveryone ? setPublic(entry, false) : remove(entry))} data-component="PrivateMessengers">×</button>
                </>
              ) : entry.href ? (
                <a className="messenger-circle" href={entry.href} aria-label={t("profile.a11yOpenMessenger", { name })} title={entry.value}
                  {...(external(entry.href) ? { target: "_blank", rel: "noopener noreferrer" } : {})} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry.field)} />
                </a>
              ) : entry.field === "signal" ? (
                // A Signal username has no link that opens it: copy it, as on other people's profiles.
                <button type="button" className="messenger-circle" aria-label={t("profile.a11yCopySignal", { value: entry.value })} title={entry.value}
                  onClick={() => void navigator.clipboard.writeText(entry.value).then(() => notify(t("profile.signalCopied")), () => notify(t("profile.signalCopyFailed")))}
                  data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry.field)} />
                </button>
              ) : (
                <span className="messenger-circle" role="img" aria-label={name} title={entry.value} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry.field)} />
                </span>
              )}
              {everyone && !editing ? <span className="public-badge" aria-hidden="true" title={t("profile.everyoneCanSee")} data-component="PrivateMessengers"><GlobeIcon /></span> : null}
              <small data-component="PrivateMessengers">{messengerCaption(entry)}</small>
            </li>
          );
        })}
        <li data-component="PrivateMessengers">
          <button type="button" className="messenger-circle add-circle" aria-label={t("profile.a11yAddMessenger")} aria-expanded={!!form && !form.replacing}
            disabled={!loaded}
            onClick={() => { setError(""); setStatus(""); setEditing(false); setForm(form && !form.replacing ? null : { field: "signal", value: "", }); }} data-component="PrivateMessengers">
            <span aria-hidden="true">+</span>
          </button>
          <small data-component="PrivateMessengers">{t("common.add")}</small>
        </li>
      </ul>
      {shown.length ? null : (
        <p className="row-hint" data-testid="own-messengers-empty" data-component="PrivateMessengers">
          {forEveryone ? t("profile.messengersEmptyPublic") : t("profile.messengersEmptyMet")}
        </p>
      )}
      {shown.length ? (
        <button type="button" className="edit-toggle" aria-pressed={editing} onClick={() => { setEditing(!editing); setForm(null); }} data-component="PrivateMessengers">
          {editing ? t("common.done") : t("common.edit")}
        </button>
      ) : null}
      {form ? (
        <form className="private-form" onSubmit={(event) => void submit(event)} data-component="PrivateMessengers">
          <label data-component="PrivateMessengers">
            <span>{t("profile.messengerType")}</span>
            <select value={form.field} disabled={!!form.replacing} onChange={(event) => { setError(""); setForm({ ...form, field: event.target.value as MessengerField }); }}>
              {MESSENGER_FIELDS.map(({ id, label }) => <option key={id} value={id}>{label}</option>)}
            </select>
          </label>
          <label data-component="PrivateMessengers">
            <span>{fieldLabel(form.field)}</span>
            <input value={form.value} autoFocus autoComplete="off" placeholder={MESSENGER_FIELDS.find(({ id }) => id === form.field)!.placeholder}
              aria-invalid={!!error || undefined} onChange={(event) => { setError(""); setForm({ ...form, value: event.target.value }); }} />
          </label>
          {!form.replacing && privateOnly.length ? (
            <div className="show-existing" role="group" aria-labelledby="show-existing-label" data-component="PrivateMessengers">
              <span id="show-existing-label">{t("profile.showExisting")}</span>
              <div className="show-existing-list" data-component="PrivateMessengers">
                {privateOnly.map((entry) => (
                  <button key={entry.id} type="button" className="pill" aria-label={t("profile.a11yShowExisting", { field: fieldLabel(entry.field), value: entry.value })}
                    onClick={() => void setPublic(entry, true)} data-component="PrivateMessengers">
                    <GlobeIcon /> {entry.value}
                  </button>
                ))}
              </div>
            </div>
          ) : null}
          {error ? <p role="alert" className="private-error" data-component="PrivateMessengers">{error}</p> : null}
          <div className="private-form-actions" data-component="PrivateMessengers">
            <button type="button" className="button" onClick={() => { setForm(null); setError(""); }}>{t("common.cancel")}</button>
            <button type="submit" className="button primary">{t("common.save")}</button>
          </div>
        </form>
      ) : null}
      <p className="row-hint" role="status" data-component="PrivateMessengers">{status}</p>
    </section>
  );
}
