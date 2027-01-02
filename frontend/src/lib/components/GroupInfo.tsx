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
import { GROUP_NAME_MAX, groupMax, groupAvatar, groupFullText } from "#lib/group-chats";
import { GroupMemberPicker } from "./NewGroupDialog";
import GroupInviteSheet from "./GroupInviteSheet";
import { REFINED } from "#lib/refined";
import { planLimits } from "#lib/plan-limits";
import BottomSheet from "./BottomSheet";
import GroupInviteLink, { type InviteLinkActions } from "./GroupInviteLink";
import type { GroupInviteLink as InviteLinkValue } from "#lib/group-invite";
import { MUTE_CHOICES, type MuteChoice } from "#lib/chat-actions";
import type { GroupPhoto } from "#lib/backend/types";
import type { Conversation, Person } from "#lib/types";
import "./NewGroupDialog.css";
import "./GroupInfo.css";
import { encryptionPhrase } from "#lib/encryption-label";
import { t, useLanguage } from "#lib/i18n";
import { CommunityReviewNotice } from "./CommunityReviewSettings";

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
  useLanguage();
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
    if (await run("rename", () => props.onRename(name), t("groups.renameError"))) setRenaming(false);
  }
  async function photo(cropped: Blob) {
    const file = new File([cropped], "group-photo.jpg", { type: "image/jpeg" });
    await run("photo", async () => {
      const prepared = await prepareProfilePhoto(file);
      await props.onSetPhoto({ thumb: prepared.thumb, large: prepared.large });
    }, t("groups.photoSaveError"));
  }
  const query = search.trim().toLocaleLowerCase();
  const addable = candidates.filter((p) => !query || `${p.name} ${p.privateName ?? ""} ${p.handle}`.toLocaleLowerCase().includes(query));

  if (view === "link" && props.inviteLink) {
    return (
      <BottomSheet heading={t("groups.inviteViaLink")} closeLabel={t("groups.a11yCloseInfo")} onClose={onClose}
        backLabel={t("groups.a11yBackToInfo")} onBack={() => setView("info")}
        className="new-group-dialog group-invite-dialog" data-component="GroupInfo">
        <GroupInviteLink members={members.length} max={groupMax(meta)} groupName={chat.title} actions={props.inviteLink} onNotice={props.onNotice}
          {...(props.initial?.view === "link" && props.initial.link !== undefined ? { initial: props.initial.link } : {})} />
      </BottomSheet>
    );
  }

  if (REFINED && view === "add") return <GroupInviteSheet groupName={chat.title} people={props.candidates} members={members.length} max={groupMax(meta)} limited={!!planLimits.value.free && meta.creatorId === "me"} onAdd={props.onAdd}
    onLink={admin ? () => setView("link") : undefined} onBack={() => setView("info")} onDone={() => setView("info")} onClose={onClose} />;

  return (
    <Modal aria-labelledby="group-info-title" onClose={onClose} className="group-info-dialog" data-component="GroupInfo">
      <div className="ng-heading" data-component="GroupInfo">
        {view !== "info" ? (
          <button type="button" className="ng-back" aria-label={t("groups.a11yBackToInfo")} onClick={() => setView("info")} disabled={!!busy} data-component="GroupInfo">‹</button>
        ) : null}
        <h2 id="group-info-title" data-component="GroupInfo">{view === "add" ? t("groups.addPeople") : view === "leave" ? t("groups.leaveTitle") : view === "mute" ? t("groups.muteNotifications") : t("groups.info")}</h2>
        <button type="button" className="ng-close" aria-label={t("groups.a11yCloseInfo")} onClick={onClose} data-component="GroupInfo">×</button>
      </div>

      {view === "info" ? (
        <>
          <section className="gi-top" data-component="GroupInfo">
            <img className="gi-photo" src={groupAvatar(chat)} alt={chat.group?.photo ? t("groups.a11yPhoto") : ""} data-component="GroupInfo" />
            {renaming ? (
              <form className="gi-rename" onSubmit={rename} data-component="GroupInfo">
                <label data-component="GroupInfo">
                  {t("groups.nameLabel")}
                  <input value={name} maxLength={GROUP_NAME_MAX} required autoFocus onChange={(event) => setName(event.currentTarget.value)} data-component="GroupInfo" />
                </label>
                <div className="gi-row-actions" data-component="GroupInfo">
                  <button type="button" className="button outline" onClick={() => { setRenaming(false); setName(meta.name || chat.title); }} disabled={!!busy} data-component="GroupInfo">{t("common.cancel")}</button>
                  <button type="submit" className="button primary" disabled={!!busy || !name.trim()} data-component="GroupInfo">{busy === "rename" ? t("groups.checking") : t("common.save")}</button>
                </div>
              </form>
            ) : (
              <>
                <h3 className="gi-name" data-component="GroupInfo">{chat.title}</h3>
                <p className="gi-sub" data-component="GroupInfo">
                  {t("groups.memberCount", { count: members.length })}
                  {chat.community?.moderation?.tier !== "cloud_review" && <>
                    {" · "}<span data-encryption={chat.postQuantum ? "post-quantum" : "classical"}>{encryptionPhrase(chat.postQuantum)}</span>
                  </>}
                </p>
              </>
            )}
            {admin && !renaming ? (
              <div className="gi-row-actions" data-component="GroupInfo">
                <button type="button" className="button outline" onClick={() => setRenaming(true)} disabled={!!busy} data-component="GroupInfo">{t("groups.rename")}</button>
                <ImageUpload className={["button", "outline", busy ? "disabled" : ""].filter(Boolean).join(" ")} label={t("groups.choosePhoto")} component="GroupInfo" disabled={!!busy} onChoose={setPhotoFile}>
              {busy === "photo" ? t("groups.checking") : chat.group?.photo ? t("groups.changePhoto") : t("groups.addPhoto")}
            </ImageUpload>
                {chat.group?.photo ? (
                  <button type="button" className="button outline" onClick={() => void run("photo", () => props.onSetPhoto(null), t("groups.photoRemoveError"))} disabled={!!busy} data-component="GroupInfo">{t("groups.removePhoto")}</button>
                ) : null}
              </div>
            ) : null}
          </section>
          {error ? <p className="error" role="alert" data-component="GroupInfo">{error}</p> : null}
          <button type="button" className="gi-option" aria-pressed={muted} onClick={() => (muted ? onMute(null) : setView("mute"))} data-component="GroupInfo">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
              {muted ? <path d="M11 5 6 9H3v6h3l5 4zM16 9l6 6M22 9l-6 6" /> : <path d="M11 5 6 9H3v6h3l5 4zM15.5 8.5a5 5 0 0 1 0 7M19 5a10 10 0 0 1 0 14" />}
            </svg>
            <span>{muted ? t("chats.actionUnmute") : t("groups.muteNotifications")}</span>
          </button>
          {admin ? (
            <button type="button" className="gi-option" onClick={() => setView("link")} disabled={!!busy} data-component="GroupInfo">
              <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1" /></svg>
              <span>{t("groups.inviteViaLink")}</span>
            </button>
          ) : null}
          <div className="gi-members-head" data-component="GroupInfo">
            <h3 data-component="GroupInfo">{members.length >= groupMax(meta) ? groupFullText(members.length, groupMax(meta)) : t("groups.membersOfMax", { count: members.length, max: groupMax(meta) })}</h3>
            {admin ? (
              <button type="button" className="button outline" disabled={!!busy || members.length >= groupMax(meta)} onClick={() => { setPicked([]); setView("add"); }} data-component="GroupInfo">{t("groups.addPeople")}</button>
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
                      <strong data-component="GroupInfo">{id === "me" ? t("chats.you") : p.name}</strong>
                      {isAdmin ? <small data-component="GroupInfo">{creator ? t("groups.creatorAdmin") : t("groups.adminRole")}</small> : null}
                    </span>
                  </button>
                  {manageable ? (
                    <button type="button" className="gi-more" aria-label={t("groups.a11yOptionsFor", { name: p.name })} aria-expanded={menu === id} onClick={() => setMenu(menu === id ? "" : id)} disabled={!!busy} data-component="GroupInfo">⋯</button>
                  ) : null}
                  {manageable && menu === id ? (
                    <div className="gi-menu" role="group" aria-label={t("groups.a11yManage", { name: p.name })} data-component="GroupInfo">
                      {!creator ? (
                        <button type="button" onClick={() => void run("role", () => props.onSetAdmin(id, !isAdmin), t("groups.roleError")).then((ok) => ok && setMenu(""))} data-component="GroupInfo">
                          {isAdmin ? t("groups.removeAdmin") : t("groups.makeAdmin")}
                        </button>
                      ) : null}
                      {!creator ? (
                        <button type="button" className="danger" onClick={() => void run("remove", () => props.onRemove(id), t("groups.removeError")).then((ok) => ok && setMenu(""))} data-component="GroupInfo">
                          {t("groups.removeFromGroup")}
                        </button>
                      ) : <p data-component="GroupInfo">{t("groups.creatorStaysAdmin")}</p>}
                    </div>
                  ) : null}
                </li>
              );
            })}
          </ul>
          <button type="button" className="gi-option danger" onClick={() => setView("leave")} disabled={!!busy} data-component="GroupInfo">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10" /></svg>
            <span>{t("groups.leaveGroup")}</span>
          </button>
          {chat.community?.moderation?.tier === "cloud_review" ? (
            <CommunityReviewNotice policy={chat.community.moderation} />
          ) : (
            <p className="gi-privacy" data-component="GroupInfo">
              {t("groups.privacyNote", { encryption: encryptionPhrase(chat.postQuantum) })}
            </p>
          )}
        </>
      ) : null}

      {view === "add" ? (
        <>
          <GroupMemberPicker people={addable} selected={picked} search={search} onSearch={setSearch}
            onToggle={(id) => setPicked((list) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]))}
            max={groupMax(meta) - members.length} />
          <p className="ng-note" data-component="GroupInfo">{t("groups.newMembersNote")}</p>
          {error ? <p className="error" role="alert" data-component="GroupInfo">{error}</p> : null}
          <div className="ng-actions" data-component="GroupInfo">
            <button type="button" className="button primary" disabled={!picked.length || !!busy}
              onClick={() => void run("add", () => props.onAdd(picked), t("groups.addError")).then((ok) => ok && setView("info"))} data-component="GroupInfo">
              {busy === "add" ? t("groups.adding") : picked.length > 1 ? t("groups.addCount", { count: picked.length }) : t("common.add")}
            </button>
          </div>
        </>
      ) : null}


      {view === "mute" ? (
        <div className="gi-choices" data-component="GroupInfo">
          {MUTE_CHOICES.map((choice) => (
            <button key={choice.id} type="button" className="gi-option" onClick={() => { onMute(choice.id); setView("info"); }} data-component="GroupInfo">
              {t(choice.labelKey)}
            </button>
          ))}
        </div>
      ) : null}

      {view === "leave" ? (
        <>
          <p data-component="GroupInfo">{t("groups.leaveBody", { name: chat.title })}</p>
          {error ? <p className="error" role="alert" data-component="GroupInfo">{error}</p> : null}
          <div className="ng-actions" data-component="GroupInfo">
            <button type="button" className="button outline" onClick={() => setView("info")} disabled={!!busy} data-component="GroupInfo">{t("common.cancel")}</button>
            <button type="button" className="button danger" onClick={() => void run("leave", props.onLeave, t("groups.leaveError"))} disabled={!!busy} data-component="GroupInfo">
              {busy === "leave" ? t("groups.leaving") : t("groups.leaveGroup")}
            </button>
          </div>
        </>
      ) : null}
      {photoFile ? <ContactImageCrop file={photoFile} shape="picture" label={t("groups.cropPhoto")}
        onCancel={() => setPhotoFile(undefined)}
        onSave={async (cropped) => { await photo(cropped); setPhotoFile(undefined); }} /> : null}
    </Modal>
  );
}
