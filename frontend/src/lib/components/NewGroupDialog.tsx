import BottomSheet from "./BottomSheet";
/**
 * "New group" (docs/specs/group-chats.md; owner correction 5 Dec 2026), opened from the Chats
 * plus / "Start a conversation" chooser. Two steps: the group's name (required) and an optional
 * photo, then "Invite people": the 4 people you most recently chatted with and a search for
 * everyone else. That step can be skipped: a group can start with only you, and people join
 * later through its invite link. The name is checked against the community guidelines and the
 * photo like a profile picture before anything is created. `GroupMemberPicker` is reused by the
 * group info screen to add people. Apple: `NewGroupView.swift`.
 */
import { useState, type FormEvent } from "react";
import ContactImageCrop from "./ContactImageCrop";
import ImageUpload from "./ImageUpload";
import { avatarSrc } from "#lib/media";
import { prepareProfilePhoto } from "#lib/demo-post-media";
import { friendlyError } from "#lib/backend/errors";
import { REJECTION_TEXT, profileImageRejection } from "#lib/profile-images";
import { GROUP_MEMBER_MAX, GROUP_NAME_MAX } from "#lib/group-chats";
import GroupLimitSheet from "./GroupLimitSheet";
import type { GroupPhoto } from "#lib/backend/types";
import type { Person } from "#lib/types";
import { t, useLanguage } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import { relationOf } from "#lib/circle-order";
import InvitePicture from "./InvitePicture";
import Lucide from "./Lucide";
import "./NewGroupDialog.css";

interface PickerProps {
  /** Everyone you could add (already filtered to people you've met and close friends). */
  people: Person[];
  selected: string[];
  onToggle: (id: string) => void;
  search: string;
  onSearch: (value: string) => void;
  /** Most people that can still be chosen. */
  max?: number;
  /** Somebody more is chosen although `max` is reached; without it the others can't be chosen. */
  onFull?: () => void;
  /** Shown while the search is empty ("Recent chats"); without it, everyone is listed. */
  recent?: Person[];
  /** Refined design: opens the invite link with its QR code. */
  onLink?: () => void;
}

export function GroupMemberPicker({ people, selected, onToggle, search, onSearch, max = GROUP_MEMBER_MAX - 1, onFull, recent, onLink }: PickerProps) {
  useLanguage();
  const full = selected.length >= max;
  const choose = (id: string, on: boolean) => (!on && full ? onFull?.() : onToggle(id));
  const browsing = !!recent && !search.trim();
  // While browsing recent chats, people chosen through a search stay visible.
  const list = browsing ? [...recent, ...people.filter((p) => selected.includes(p.id) && !recent.some((r) => r.id === p.id))] : people;
  if (REFINED) return (
    <div className="invite-people" data-component="NewGroupDialog">
      <div className="invite-search">
        <Lucide name="search" size={20} />
        <input type="search" aria-label={t("groups.inviteSearchName")} placeholder={t("groups.inviteSearchName")} value={search} onChange={(event) => onSearch(event.currentTarget.value)} />
        {onLink ? <button type="button" aria-label={t("groups.inviteViaLink")} title={t("groups.inviteViaLink")} onClick={onLink}><Lucide name="qr-code" size={20} /></button> : null}
      </div>
      <p className="sr-only" role="status">{selected.length ? t("groups.selectedCount", { count: selected.length }) : ""}</p>
      {list.length ? <div className="invite-rows" role="group" aria-label={t("groups.a11yPeople")}>
        {list.map((person) => {
          const on = selected.includes(person.id);
          return <button key={person.id} type="button" role="checkbox" aria-checked={on} disabled={!on && full && !onFull} onClick={() => choose(person.id, on)}>
            <img src={avatarSrc(person)} alt="" />
            <span className="invite-name"><strong dir="auto">{person.name}</strong>
              <small dir="auto">{[person.privateName && person.privateName !== person.name ? person.privateName : "", relationOf(person) === "close" ? t("profile.relationClose") : t("profile.relationMet")].filter(Boolean).join(" · ")}</small></span>
            <span className="invite-check" aria-hidden="true">{on ? <Lucide name="check" size={18} stroke={3} /> : null}</span>
          </button>;
        })}
      </div> : <p className="group-empty" data-component="NewGroupDialog">{search ? t("chats.noPeopleMatch") : recent ? t("groups.noRecentChats") : t("groups.needConnection")}</p>}
    </div>
  );
  return (
    <div className="group-picker" data-component="NewGroupDialog">
      <label className="group-search" data-component="NewGroupDialog">
        {recent ? t("groups.searchMorePeople") : t("chats.searchPeople")}
        <input type="search" placeholder={t("chats.searchPlaceholder")} value={search} onChange={(event) => onSearch(event.currentTarget.value)} data-component="NewGroupDialog" />
      </label>
      <p className="group-count" role="status" data-component="NewGroupDialog">
        {selected.length ? t("groups.selectedCount", { count: selected.length }) : browsing ? t("groups.recentChats") : recent ? t("groups.yourPeople") : t("groups.metAndClose")}
      </p>
      <div className="group-people" role="group" aria-label={t("groups.a11yPeople")} data-component="NewGroupDialog">
        {list.length ? list.map((person) => {
          const on = selected.includes(person.id);
          return (
            <button key={person.id} type="button" role="checkbox" aria-checked={on} disabled={!on && full && !onFull}
              className={on ? "on" : ""} onClick={() => choose(person.id, on)} data-component="NewGroupDialog">
              <img src={avatarSrc(person)} alt="" data-component="NewGroupDialog" />
              <span data-component="NewGroupDialog">
                <strong data-component="NewGroupDialog">{person.name}</strong>
                {[person.privateName && person.privateName !== person.name ? person.privateName : "", person.handle ? (person.handle.startsWith("@") ? person.handle : `@${person.handle}`) : ""].filter(Boolean).length ? (
                  <small data-component="NewGroupDialog">
                    {[person.privateName && person.privateName !== person.name ? person.privateName : "", person.handle ? (person.handle.startsWith("@") ? person.handle : `@${person.handle}`) : ""].filter(Boolean).join(" · ")}
                  </small>
                ) : null}
              </span>
              <span className="tick" aria-hidden="true" data-component="NewGroupDialog">{on ? "✓" : ""}</span>
            </button>
          );
        }) : (
          <p className="group-empty" data-component="NewGroupDialog">
            {search ? t("chats.noPeopleMatch") : recent ? t("groups.noRecentChats") : t("groups.needConnection")}
          </p>
        )}
      </div>
    </div>
  );
}

interface Props {
  /** Everyone you could invite (people you've met and close friends). */
  people: Person[];
  /** The 4 people you most recently chatted with. */
  recent: Person[];
  /** Creates the group (checks included) and resolves to its chat id. */
  onCreate: (name: string, personIds: string[], photo?: GroupPhoto) => Promise<string>;
  onCreated: (chatId: string) => void;
  onClose: () => void;
  /** Most people in the group, you included. */
  max?: number;
  /** Without Plus: what to do instead shows when somebody more is chosen. */
  limited?: boolean;
  /** A group photo can be added (guests can't send files yet). */
  photos?: boolean;
  /** Initial state, for previews. */
  initial?: { step?: "details" | "people"; selected?: string[]; name?: string; error?: string };
}

export default function NewGroupDialog({ people, recent, onCreate, onCreated, onClose, initial, max = GROUP_MEMBER_MAX, limited, photos = true }: Props) {
  const [tooMany, setTooMany] = useState(false);
  const [step, setStep] = useState(initial?.step ?? "details");
  const [selected, setSelected] = useState<string[]>(initial?.selected ?? []);
  const [search, setSearch] = useState("");
  useLanguage();
  const [name, setName] = useState(initial?.name ?? "");
  const [nameMissing, setNameMissing] = useState(false);
  const [photo, setPhoto] = useState<(GroupPhoto & { preview: string }) | null>(null);
  const [photoFile, setPhotoFile] = useState<File>();
  const [busy, setBusy] = useState<"" | "photo" | "create">("");
  const [error, setError] = useState(initial?.error ?? "");
  const query = search.trim().toLocaleLowerCase();
  const shown = people.filter((person) => !query || `${person.name} ${person.privateName ?? ""} ${person.handle}`.toLocaleLowerCase().includes(query));
  const toggle = (id: string) => setSelected((list) => (list.includes(id) ? list.filter((entry) => entry !== id) : [...list, id]));

  async function pick(cropped: Blob) {
    const file = new File([cropped], "group-photo.jpg", { type: "image/jpeg" });
    setBusy("photo");
    setError("");
    try {
      const prepared = await prepareProfilePhoto(file);
      if (photo) URL.revokeObjectURL(photo.preview);
      setPhoto({ thumb: prepared.thumb, large: prepared.large, preview: URL.createObjectURL(prepared.thumb) });
    } catch (failure) {
      setError((failure as Error).message);
    } finally {
      setBusy("");
    }
  }
  function next(event: FormEvent) {
    event.preventDefault();
    if (busy) return;
    if (!name.trim()) {
      setNameMissing(true);
      return;
    }
    setError("");
    setStep("people");
  }
  async function create(ids: string[]) {
    if (busy || !name.trim()) return;
    setBusy("create");
    setError("");
    try {
      const id = await onCreate(name, ids, photo ? { thumb: photo.thumb, large: photo.large } : undefined);
      if (photo) URL.revokeObjectURL(photo.preview);
      onCreated(id);
    } catch (failure) {
      const reason = profileImageRejection(failure);
      const raw = (failure as Error).message ?? "";
      const text = raw.includes("image_") ? (reason === "no_face" ? REJECTION_TEXT.guidelines : REJECTION_TEXT[reason]) : friendlyError(failure, raw || t("groups.createError"));
      setError(text);
      setBusy("");
      // The name or photo was refused: back to where they can be changed.
      if (/guideline|name|photo|image/i.test(raw + text)) setStep("details");
    }
  }

  return (
    <BottomSheet heading={step === "details" ? t("groups.newGroup") : t("groups.invitePeople")}
      picture={step === "people" ? <InvitePicture people={selected.length ? people.filter(({ id }) => selected.includes(id)) : recent} /> : undefined} tint={step === "people" ? "#4b3d6b" : undefined} note={step === "people" ? name.trim() : undefined}
      closeLabel={t("groups.a11yCloseNewGroup")} backLabel={t("groups.a11yBackToName")} backDisabled={!!busy}
      onBack={step === "people" ? () => setStep("details") : undefined}
      onClose={onClose} className="new-group-dialog" data-component="NewGroupDialog"
      footer={<div className="ng-actions" data-component="NewGroupDialog">
        {step === "details" ? (
          <button key="next" type="submit" form="ng-details-form" className="button primary" data-incomplete={!name.trim() || undefined} data-component="NewGroupDialog">{t("common.next")}</button>
        ) : (
          <>
            <button key="skip" type="button" className="button outline" disabled={!!busy} onClick={() => void create([])} data-component="NewGroupDialog">
              {t("groups.skip")}
            </button>
            <button key="create" type="button" className="button primary" disabled={!!busy} onClick={() => void create(selected)} data-component="NewGroupDialog">
              {busy === "create" ? t("groups.creating") : t("groups.createGroup")}
            </button>
          </>
        )}
      </div>}>
      {step === "details" ? (
        <form id="ng-details-form" className="ng-details" onSubmit={next} noValidate data-component="NewGroupDialog">
          <label data-component="NewGroupDialog">
            {t("groups.nameLabel")}
            <input value={name} maxLength={GROUP_NAME_MAX} required autoFocus placeholder={t("groups.namePlaceholder")} aria-invalid={nameMissing && !name.trim()}
              aria-describedby={nameMissing && !name.trim() ? "ng-name-missing" : undefined}
              onChange={(event) => { setName(event.currentTarget.value); setNameMissing(false); }} data-component="NewGroupDialog" />
          </label>
          {nameMissing && !name.trim() ? <p id="ng-name-missing" className="error" role="alert" data-component="NewGroupDialog">{t("groups.nameMissing")}</p> : null}
          {photos ? <div className="ng-photo" data-component="NewGroupDialog">
            {photo ? <img src={photo.preview} alt={t("groups.a11yPhoto")} data-component="NewGroupDialog" /> : (
              <span className="ng-photo-empty" aria-hidden="true" data-component="NewGroupDialog">
                <svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round"><circle cx="9" cy="8" r="3.2" /><circle cx="17" cy="9.5" r="2.4" /><path d="M3.5 19c.6-3.2 2.9-5 5.5-5s4.9 1.8 5.5 5M14.5 14.6c.8-.4 1.6-.6 2.5-.6 2.1 0 3.8 1.4 4.3 4" /></svg>
              </span>
            )}
            <ImageUpload className="button outline ng-photo-choose" label={t("groups.choosePhoto")} component="NewGroupDialog" disabled={!!busy} onChoose={setPhotoFile}>
              {busy === "photo" ? t("groups.preparing") : photo ? t("groups.changePhoto") : t("groups.addAPhoto")}
            </ImageUpload>
            {photo ? (
              <button type="button" className="text-button" onClick={() => { URL.revokeObjectURL(photo.preview); setPhoto(null); }} disabled={!!busy} data-component="NewGroupDialog">{t("common.remove")}</button>
            ) : null}
          </div> : null}
          <p className="ng-note" data-component="NewGroupDialog">
            {t("groups.nameNote")}
          </p>
          {error ? <p className="error" role="alert" data-component="NewGroupDialog">{error}</p> : null}
        </form>
      ) : (
        <div className="ng-invite" data-component="NewGroupDialog">
          <p className="ng-note" data-component="NewGroupDialog">
            {t("groups.inviteNote", { max })}
          </p>
          <GroupMemberPicker people={shown} recent={recent} selected={selected} onToggle={toggle} search={search} onSearch={setSearch} max={max - 1} onFull={limited ? () => setTooMany(true) : undefined} />
          {error ? <p className="error" role="alert" data-component="NewGroupDialog">{error}</p> : null}
        </div>
      )}
      {tooMany ? <GroupLimitSheet onClose={() => setTooMany(false)} /> : null}
      {photoFile ? <ContactImageCrop file={photoFile} shape="picture" label={t("groups.cropPhoto")}
        onCancel={() => setPhotoFile(undefined)}
        onSave={async (cropped) => { await pick(cropped); setPhotoFile(undefined); }} /> : null}
    </BottomSheet>
  );
}
