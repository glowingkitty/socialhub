/**
 * Group info (docs/specs/group-chats.md), opened from a group chat's header: photo, name,
 * members with their roles, mute, and leave. Admins also rename, change the photo, add and
 * remove people and make others admins (the creator always stays one). Every change shows up
 * as a line in the chat. Apple: `GroupInfoView.swift`.
 */
import { useState, type FormEvent } from "react";
import ContactImageCrop from "./ContactImageCrop";
import ImageUpload from "./ImageUpload";
import Modal from "#lib/Modal";
import { avatarSrc } from "#lib/media";
import { prepareProfilePhoto } from "#lib/demo-post-media";
import { friendlyError } from "#lib/backend/errors";
import { REJECTION_TEXT, profileImageRejection } from "#lib/profile-images";
import { GROUP_MEMBER_MAX, GROUP_NAME_MAX, groupAvatar, groupFullText } from "#lib/group-chats";
import { GroupMemberPicker } from "./NewGroupDialog";
import GroupInviteLink, { type InviteLinkActions } from "./GroupInviteLink";
import type { GroupInviteLink as InviteLinkValue } from "#lib/group-invite";
import { MUTE_CHOICES, type MuteChoice } from "#lib/chat-actions";
import type { GroupPhoto } from "#lib/backend/types";
import type { Conversation, Person } from "#lib/types";
import "./NewGroupDialog.css";
import "./GroupInfo.css";
import { encryptionPhrase } from "#lib/encryption-label";

interface Props {
  chat: Conversation;
  /** Resolves an app person id ("me" included). */
  person: (id: string) => Person;
  /** People you could add (met and close friends who aren't members). */
  candidates: Person[];
  muted: boolean;
  /** A mute choice, or `null` to unmute (the same choices as the chat list's mute). */
  onMute: (choice: MuteChoice | null) => void;
  onAdd: (ids: string[]) => Promise<void>;
  onRemove: (id: string) => Promise<void>;
  onSetAdmin: (id: string, admin: boolean) => Promise<void>;
  onRename: (name: string) => Promise<void>;
  onSetPhoto: (photo: GroupPhoto | null) => Promise<void>;
  onLeave: () => Promise<void>;
  onOpenProfile: (id: string) => void;
  onClose: () => void;
  /** Admins: the invite link (docs/specs/group-invite-links.md). */
  inviteLink: InviteLinkActions;
  onNotice?: (text: string) => void;
  /** Initial view, for previews (`link` with `link`: that invite link). */
  initial?: { view?: "info" | "add" | "leave" | "mute" | "link"; link?: InviteLinkValue | null };
}

export default function GroupInfo(props: Props) {
  const { chat, person, candidates, muted, onMute, onClose } = props;
  const meta = chat.group ?? { name: chat.title, admins: [], creatorId: chat.personIds[0] ?? "" };
  const admin = meta.admins.includes("me");
  const members = ["me", ...chat.personIds];
  const [view, setView] = useState<"info" | "add" | "leave" | "mute" | "link">(props.initial?.view ?? "info");
  const [renaming, setRenaming] = useState(false);
  const [name, setName] = useState(meta.name || chat.title);
  const [picked, setPicked] = useState<string[]>([]);
  const [search, setSearch] = useState("");
  const [photoFile, setPhotoFile] = useState<File>();
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const [menu, setMenu] = useState("");

  async function run(label: string, action: () => Promise<void>, fallback: string) {
    if (busy) return false;
    setBusy(label);
    setError("");
    try {
      await action();
      return true;
    } catch (failure) {
      const raw = (failure as Error).message ?? "";
      setError(raw.includes("image_") ? REJECTION_TEXT[profileImageRejection(failure) === "no_face" ? "guidelines" : profileImageRejection(failure)] : friendlyError(failure, fallback));
      return false;
    } finally {
      setBusy("");
    }
  }
  async function rename(event: FormEvent) {
    event.preventDefault();
    if (await run("rename", () => props.onRename(name), "The group couldn’t be renamed.")) setRenaming(false);
  }
  async function photo(cropped: Blob) {
    const file = new File([cropped], "group-photo.jpg", { type: "image/jpeg" });
    await run("photo", async () => {
      const prepared = await prepareProfilePhoto(file);
      await props.onSetPhoto({ thumb: prepared.thumb, large: prepared.large });
    }, "The photo couldn’t be saved.");
  }
  const query = search.trim().toLocaleLowerCase();
  const addable = candidates.filter((p) => !query || `${p.name} ${p.privateName ?? ""} ${p.handle}`.toLocaleLowerCase().includes(query));

  return (
    <Modal aria-labelledby="group-info-title" onClose={onClose} className="group-info-dialog" data-component="GroupInfo">
      <div className="ng-heading" data-component="GroupInfo">
        {view !== "info" ? (
          <button type="button" className="ng-back" aria-label="Back to group info" onClick={() => setView("info")} disabled={!!busy} data-component="GroupInfo">‹</button>
        ) : null}
        <h2 id="group-info-title" data-component="GroupInfo">{view === "add" ? "Add people" : view === "leave" ? "Leave group?" : view === "mute" ? "Mute notifications" : view === "link" ? "Invite via link" : "Group info"}</h2>
        <button type="button" className="ng-close" aria-label="Close group info" onClick={onClose} data-component="GroupInfo">×</button>
      </div>

      {view === "info" ? (
        <>
          <section className="gi-top" data-component="GroupInfo">
            <img className="gi-photo" src={groupAvatar(chat)} alt={chat.group?.photo ? "Group photo" : ""} data-component="GroupInfo" />
            {renaming ? (
              <form className="gi-rename" onSubmit={rename} data-component="GroupInfo">
                <label data-component="GroupInfo">
                  Group name
                  <input value={name} maxLength={GROUP_NAME_MAX} required autoFocus onChange={(event) => setName(event.currentTarget.value)} data-component="GroupInfo" />
                </label>
                <div className="gi-row-actions" data-component="GroupInfo">
                  <button type="button" className="button outline" onClick={() => { setRenaming(false); setName(meta.name || chat.title); }} disabled={!!busy} data-component="GroupInfo">Cancel</button>
                  <button type="submit" className="button primary" disabled={!!busy || !name.trim()} data-component="GroupInfo">{busy === "rename" ? "Checking…" : "Save"}</button>
                </div>
              </form>
            ) : (
              <>
                <h3 className="gi-name" data-component="GroupInfo">{chat.title}</h3>
                <p className="gi-sub" data-component="GroupInfo">{members.length} {members.length === 1 ? "member" : "members"} · <span data-encryption={chat.postQuantum ? "post-quantum" : "classical"}>{encryptionPhrase(chat.postQuantum)}</span></p>
              </>
            )}
            {admin && !renaming ? (
              <div className="gi-row-actions" data-component="GroupInfo">
                <button type="button" className="button outline" onClick={() => setRenaming(true)} disabled={!!busy} data-component="GroupInfo">Rename</button>
                <ImageUpload className={["button", "outline", busy ? "disabled" : ""].filter(Boolean).join(" ")} label="Choose a group photo" component="GroupInfo" disabled={!!busy} onChoose={setPhotoFile}>
              {busy === "photo" ? "Checking…" : chat.group?.photo ? "Change photo" : "Add photo"}
            </ImageUpload>
                {chat.group?.photo ? (
                  <button type="button" className="button outline" onClick={() => void run("photo", () => props.onSetPhoto(null), "The photo couldn’t be removed.")} disabled={!!busy} data-component="GroupInfo">Remove photo</button>
                ) : null}
              </div>
            ) : null}
          </section>
          {error ? <p className="error" role="alert" data-component="GroupInfo">{error}</p> : null}
          <button type="button" className="gi-option" aria-pressed={muted} onClick={() => (muted ? onMute(null) : setView("mute"))} data-component="GroupInfo">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
              {muted ? <path d="M11 5 6 9H3v6h3l5 4zM16 9l6 6M22 9l-6 6" /> : <path d="M11 5 6 9H3v6h3l5 4zM15.5 8.5a5 5 0 0 1 0 7M19 5a10 10 0 0 1 0 14" />}
            </svg>
            <span>{muted ? "Unmute" : "Mute notifications"}</span>
          </button>
          {admin ? (
            <button type="button" className="gi-option" onClick={() => setView("link")} disabled={!!busy} data-component="GroupInfo">
              <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1" /></svg>
              <span>Invite via link</span>
            </button>
          ) : null}
          <div className="gi-members-head" data-component="GroupInfo">
            <h3 data-component="GroupInfo">{members.length >= GROUP_MEMBER_MAX ? groupFullText(members.length) : `${members.length} of ${GROUP_MEMBER_MAX} members`}</h3>
            {admin ? (
              <button type="button" className="button outline" disabled={!!busy || members.length >= GROUP_MEMBER_MAX} onClick={() => { setPicked([]); setView("add"); }} data-component="GroupInfo">Add people</button>
            ) : null}
          </div>
          <ul className="gi-members" data-component="GroupInfo">
            {members.map((id) => {
              const p = person(id);
              const isAdmin = meta.admins.includes(id);
              const creator = id === meta.creatorId;
              const manageable = admin && id !== "me";
              return (
                <li key={id} data-component="GroupInfo">
                  <button type="button" className="gi-member" onClick={() => id !== "me" && props.onOpenProfile(id)} disabled={id === "me"} data-component="GroupInfo">
                    <img src={avatarSrc(p)} alt="" data-component="GroupInfo" />
                    <span data-component="GroupInfo">
                      <strong data-component="GroupInfo">{id === "me" ? "You" : p.name}</strong>
                      {isAdmin ? <small data-component="GroupInfo">{creator ? "Creator · admin" : "Admin"}</small> : null}
                    </span>
                  </button>
                  {manageable ? (
                    <button type="button" className="gi-more" aria-label={`Options for ${p.name}`} aria-expanded={menu === id} onClick={() => setMenu(menu === id ? "" : id)} disabled={!!busy} data-component="GroupInfo">⋯</button>
                  ) : null}
                  {manageable && menu === id ? (
                    <div className="gi-menu" role="group" aria-label={`Manage ${p.name}`} data-component="GroupInfo">
                      {!creator ? (
                        <button type="button" onClick={() => void run("role", () => props.onSetAdmin(id, !isAdmin), "That didn’t work. Try again.").then((ok) => ok && setMenu(""))} data-component="GroupInfo">
                          {isAdmin ? "Remove as admin" : "Make admin"}
                        </button>
                      ) : null}
                      {!creator ? (
                        <button type="button" className="danger" onClick={() => void run("remove", () => props.onRemove(id), "They couldn’t be removed. Try again.").then((ok) => ok && setMenu(""))} data-component="GroupInfo">
                          Remove from group
                        </button>
                      ) : <p data-component="GroupInfo">The creator stays an admin.</p>}
                    </div>
                  ) : null}
                </li>
              );
            })}
          </ul>
          <button type="button" className="gi-option danger" onClick={() => setView("leave")} disabled={!!busy} data-component="GroupInfo">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10" /></svg>
            <span>Leave group</span>
          </button>
          <p className="gi-privacy" data-component="GroupInfo">
            The group’s name, photo and messages are {encryptionPhrase(chat.postQuantum)}. To deliver messages, the server knows who is in the group and who are admins.
          </p>
        </>
      ) : null}

      {view === "add" ? (
        <>
          <GroupMemberPicker people={addable} selected={picked} search={search} onSearch={setSearch}
            onToggle={(id) => setPicked((list) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]))}
            max={GROUP_MEMBER_MAX - members.length} />
          <p className="ng-note" data-component="GroupInfo">New members see messages from when they join, not earlier ones.</p>
          {error ? <p className="error" role="alert" data-component="GroupInfo">{error}</p> : null}
          <div className="ng-actions" data-component="GroupInfo">
            <button type="button" className="button primary" disabled={!picked.length || !!busy}
              onClick={() => void run("add", () => props.onAdd(picked), "They couldn’t be added. Try again.").then((ok) => ok && setView("info"))} data-component="GroupInfo">
              {busy === "add" ? "Adding…" : picked.length > 1 ? `Add ${picked.length} people` : "Add"}
            </button>
          </div>
        </>
      ) : null}

      {view === "link" ? (
        <GroupInviteLink members={members.length} groupName={chat.title} actions={props.inviteLink} onNotice={props.onNotice}
          {...(props.initial?.view === "link" && props.initial.link !== undefined ? { initial: props.initial.link } : {})} />
      ) : null}

      {view === "mute" ? (
        <div className="gi-choices" data-component="GroupInfo">
          {MUTE_CHOICES.map((choice) => (
            <button key={choice.id} type="button" className="gi-option" onClick={() => { onMute(choice.id); setView("info"); }} data-component="GroupInfo">
              {choice.label}
            </button>
          ))}
        </div>
      ) : null}

      {view === "leave" ? (
        <>
          <p data-component="GroupInfo">You’ll stop getting messages from “{chat.title}” and can’t send any. The messages you already have stay on this device.</p>
          {error ? <p className="error" role="alert" data-component="GroupInfo">{error}</p> : null}
          <div className="ng-actions" data-component="GroupInfo">
            <button type="button" className="button outline" onClick={() => setView("info")} disabled={!!busy} data-component="GroupInfo">Cancel</button>
            <button type="button" className="button danger" onClick={() => void run("leave", props.onLeave, "You couldn’t leave the group. Try again.")} disabled={!!busy} data-component="GroupInfo">
              {busy === "leave" ? "Leaving…" : "Leave group"}
            </button>
          </div>
        </>
      ) : null}
      {photoFile ? <ContactImageCrop file={photoFile} shape="picture" label="Crop group photo"
        onCancel={() => setPhotoFile(undefined)}
        onSave={async (cropped) => { await photo(cropped); setPhotoFile(undefined); }} /> : null}
    </Modal>
  );
}
