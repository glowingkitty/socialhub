import { useState } from "react";
import { friendlyError } from "#lib/backend/errors";
import { GROUP_MEMBER_MAX } from "#lib/group-chats";
import GroupLimitSheet from "./GroupLimitSheet";
import { t, useLanguage } from "#lib/i18n";
import type { Person } from "#lib/types";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import InvitePicture from "./InvitePicture";
import { GroupMemberPicker } from "./NewGroupDialog";

export interface GroupInviteSheetProps {
  groupName: string;
  /** People you've met and close friends who aren't in the group yet. */
  people: Person[];
  /** Members now, you included. */
  members: number;
  onAdd: (ids: string[]) => Promise<void>;
  /** Opens the invite link with its QR code. */
  onLink?: () => void;
  onBack?: () => void;
  onDone: () => void;
  /** Most members. */
  max?: number;
  /** Your own group without Plus. */
  limited?: boolean;
  onClose: () => void;
}

/** "Invite people" to a group (docs/ui/refined, `S4PhInvite`). */
export default function GroupInviteSheet({ groupName, people, members, max = GROUP_MEMBER_MAX, limited, onAdd, onLink, onBack, onDone, onClose }: GroupInviteSheetProps) {
  useLanguage();
  const [tooMany, setTooMany] = useState(false);
  const [picked, setPicked] = useState<string[]>([]);
  const [search, setSearch] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const query = search.trim().toLocaleLowerCase();
  const shown = people.filter((person) => !query || `${person.name} ${person.privateName ?? ""} ${person.handle}`.toLocaleLowerCase().includes(query));
  async function invite() {
    setBusy(true);
    setError("");
    try {
      await onAdd(picked);
      onDone();
    } catch (failure) {
      setError(friendlyError(failure, t("groups.addError")));
      setBusy(false);
    }
  }
  return <BottomSheet className="group-invite-sheet" heading={t("groups.invitePeople")} note={groupName} closeLabel={t("groups.a11yCloseInvite")} tint="#4b3d6b"
    picture={<InvitePicture people={picked.length ? people.filter(({ id }) => picked.includes(id)) : people} />} backLabel={t("groups.a11yBackToInfo")} onBack={onBack} onClose={onClose}
    footer={<MainButton icon="user-plus" label={busy ? t("groups.adding") : picked.length ? t("groups.inviteCount", { count: picked.length }) : t("groups.invitePeople")} disabled={!picked.length || busy} onClick={() => void invite()} />} data-component="GroupInviteSheet">
    <GroupMemberPicker people={shown} selected={picked} search={search} onSearch={setSearch} max={max - members} onFull={limited ? () => setTooMany(true) : undefined} onLink={onLink}
      onToggle={(id) => setPicked((list) => list.includes(id) ? list.filter((entry) => entry !== id) : [...list, id])} />
    <p className="invite-note">{t("groups.newMembersNote")}</p>
    {tooMany ? <GroupLimitSheet onClose={() => setTooMany(false)} /> : null}
    {error ? <p role="alert" className="error">{error}</p> : null}
  </BottomSheet>;
}
