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
import Modal from "#lib/Modal";
import { avatarSrc } from "#lib/media";
import { prepareProfilePhoto } from "#lib/demo-post-media";
import { friendlyError } from "#lib/backend/errors";
import { REJECTION_TEXT, profileImageRejection } from "#lib/profile-images";
import { GROUP_MEMBER_MAX, GROUP_NAME_MAX } from "#lib/group-chats";
import type { GroupPhoto } from "#lib/backend/types";
import type { Person } from "#lib/types";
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
  /** Shown while the search is empty ("Recent chats"); without it, everyone is listed. */
  recent?: Person[];
}

export function GroupMemberPicker({ people, selected, onToggle, search, onSearch, max = GROUP_MEMBER_MAX - 1, recent }: PickerProps) {
  const full = selected.length >= max;
  const browsing = !!recent && !search.trim();
  // While browsing recent chats, people chosen through a search stay visible.
  const list = browsing ? [...recent, ...people.filter((p) => selected.includes(p.id) && !recent.some((r) => r.id === p.id))] : people;
  return (
    <div className="group-picker" data-component="NewGroupDialog">
      <label className="group-search" data-component="NewGroupDialog">
        {recent ? "Search for more people" : "Search your people"}
        <input type="search" placeholder="Name or username" value={search} onChange={(event) => onSearch(event.currentTarget.value)} data-component="NewGroupDialog" />
      </label>
      <p className="group-count" role="status" data-component="NewGroupDialog">
        {selected.length ? `${selected.length} selected` : browsing ? "Recent chats" : recent ? "Your people" : "People you’ve met and close friends"}
      </p>
      <div className="group-people" role="group" aria-label="People" data-component="NewGroupDialog">
        {list.length ? list.map((person) => {
          const on = selected.includes(person.id);
          return (
            <button key={person.id} type="button" role="checkbox" aria-checked={on} disabled={!on && full}
              className={on ? "on" : ""} onClick={() => onToggle(person.id)} data-component="NewGroupDialog">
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
            {search ? "No people match that search." : recent ? "No recent chats yet. Search for people, or skip and invite them by link later." : "Groups are for people you’ve met. Add a connection first."}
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
  /** Initial state, for previews. */
  initial?: { step?: "details" | "people"; selected?: string[]; name?: string; error?: string };
}

export default function NewGroupDialog({ people, recent, onCreate, onCreated, onClose, initial }: Props) {
  const [step, setStep] = useState(initial?.step ?? "details");
  const [selected, setSelected] = useState<string[]>(initial?.selected ?? []);
  const [search, setSearch] = useState("");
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
      const text = raw.includes("image_") ? (reason === "no_face" ? REJECTION_TEXT.guidelines : REJECTION_TEXT[reason]) : friendlyError(failure, raw || "The group couldn’t be created. Try again.");
      setError(text);
      setBusy("");
      // The name or photo was refused: back to where they can be changed.
      if (/guideline|name|photo|image/i.test(raw + text)) setStep("details");
    }
  }

  return (
    <Modal aria-labelledby="new-group-title" onClose={onClose} className="new-group-dialog" data-component="NewGroupDialog">
      <div className="ng-heading" data-component="NewGroupDialog">
        {step === "people" ? (
          <button type="button" className="ng-back" aria-label="Back to the group name" onClick={() => setStep("details")} disabled={!!busy} data-component="NewGroupDialog">‹</button>
        ) : null}
        <h2 id="new-group-title" data-component="NewGroupDialog">{step === "details" ? "New group" : "Invite people"}</h2>
        <button type="button" className="ng-close" aria-label="Close new group" onClick={onClose} data-component="NewGroupDialog">×</button>
      </div>
      {step === "details" ? (
        <form className="ng-details" onSubmit={next} noValidate data-component="NewGroupDialog">
          <label data-component="NewGroupDialog">
            Group name
            <input value={name} maxLength={GROUP_NAME_MAX} required autoFocus placeholder="Supper club" aria-invalid={nameMissing && !name.trim()}
              aria-describedby={nameMissing && !name.trim() ? "ng-name-missing" : undefined}
              onChange={(event) => { setName(event.currentTarget.value); setNameMissing(false); }} data-component="NewGroupDialog" />
          </label>
          {nameMissing && !name.trim() ? <p id="ng-name-missing" className="error" role="alert" data-component="NewGroupDialog">Give the group a name.</p> : null}
          <div className="ng-photo" data-component="NewGroupDialog">
            {photo ? <img src={photo.preview} alt="Group photo" data-component="NewGroupDialog" /> : (
              <span className="ng-photo-empty" aria-hidden="true" data-component="NewGroupDialog">
                <svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round"><circle cx="9" cy="8" r="3.2" /><circle cx="17" cy="9.5" r="2.4" /><path d="M3.5 19c.6-3.2 2.9-5 5.5-5s4.9 1.8 5.5 5M14.5 14.6c.8-.4 1.6-.6 2.5-.6 2.1 0 3.8 1.4 4.3 4" /></svg>
              </span>
            )}
            <ImageUpload className="button outline ng-photo-choose" label="Choose a group photo" component="NewGroupDialog" disabled={!!busy} onChoose={setPhotoFile}>
              {busy === "photo" ? "Preparing…" : photo ? "Change photo" : "Add a photo"}
            </ImageUpload>
            {photo ? (
              <button type="button" className="text-button" onClick={() => { URL.revokeObjectURL(photo.preview); setPhoto(null); }} disabled={!!busy} data-component="NewGroupDialog">Remove</button>
            ) : null}
          </div>
          <p className="ng-note" data-component="NewGroupDialog">
            The name and photo are end-to-end encrypted: only members see them. They’re checked against the community guidelines first.
          </p>
          {error ? <p className="error" role="alert" data-component="NewGroupDialog">{error}</p> : null}
          <div className="ng-actions" data-component="NewGroupDialog">
            <button type="submit" className="button primary" data-incomplete={!name.trim() || undefined} data-component="NewGroupDialog">Next</button>
          </div>
        </form>
      ) : (
        <div className="ng-invite" data-component="NewGroupDialog">
          <p className="ng-note" data-component="NewGroupDialog">
            Up to {GROUP_MEMBER_MAX} people, you included. You can skip this and share the group’s invite link later.
          </p>
          <GroupMemberPicker people={shown} recent={recent} selected={selected} onToggle={toggle} search={search} onSearch={setSearch} />
          {error ? <p className="error" role="alert" data-component="NewGroupDialog">{error}</p> : null}
          <div className="ng-actions" data-component="NewGroupDialog">
            <button type="button" className="button outline" disabled={!!busy} onClick={() => void create([])} data-component="NewGroupDialog">
              Skip
            </button>
            <button type="button" className="button primary" disabled={!!busy} onClick={() => void create(selected)} data-component="NewGroupDialog">
              {busy === "create" ? "Creating…" : "Create group"}
            </button>
          </div>
        </div>
      )}
      {photoFile ? <ContactImageCrop file={photoFile} shape="picture" label="Crop group photo"
        onCancel={() => setPhotoFile(undefined)}
        onSave={async (cropped) => { await pick(cropped); setPhotoFile(undefined); }} /> : null}
    </Modal>
  );
}
