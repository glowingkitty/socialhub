import { useCallback, useEffect, useState } from "react";
import { backend } from "#lib/backend";
import type { CommunityBackend, SpaceCommunity } from "#lib/backend/types";
import { demo } from "#lib/demo";
import { t } from "#lib/i18n";
import type { SpaceItem } from "#lib/types";
import CommunityDetailSheet from "./CommunityDetailSheet";
import CommunityCreateSheet from "./CommunityCreateSheet";
import Icon from "./Icon";
import SpaceExplainer from "./SpaceExplainer";
import { REFINED } from "#lib/refined";
import ItemCard from "./ItemCard";
import TypePicture from "./TypePicture";
import { pictureType } from "#lib/type-pictures";
import { canCreateGroups } from "#lib/group-chats";

interface Props {
  space: SpaceItem;
  spaces: SpaceItem[];
  onCreated: (result: { id: string; channelId: string }) => void;
  /** Component previews and tests; the live app uses the backend's communities. */
  api?: CommunityBackend;
}

export default function SpaceCommunities({ space, spaces, onCreated, api: injected }: Props) {
  const api = injected ?? backend().communities;
  const [links, setLinks] = useState<SpaceCommunity[]>([]);
  const [managing, setManaging] = useState(false);
  const [creating, setCreating] = useState(false);
  const [opened, setOpened] = useState<string>();
  const [loading, setLoading] = useState(!!api);
  const [error, setError] = useState(false);
  const refresh = useCallback(async () => {
    if (!api) return;
    setError(false);
    try {
      if (canCreateGroups()) {
        try {
          setLinks(await api.manageSpace(space.id));
          setManaging(true);
          return;
        } catch {
          setManaging(false);
        }
      }
      setLinks(await api.atSpace(space.id));
    } catch {
      setError(true);
    } finally {
      setLoading(false);
    }
  }, [api, space.id]);
  useEffect(() => { void refresh(); }, [refresh]);

  async function changeLink(id: string, approve: boolean) {
    if (!api) return;
    try {
      if (approve) await api.approveLink(space.id, id);
      else await api.removeLink(space.id, id);
      await refresh();
    } catch {
      setError(true);
    }
  }

  return <section className="space-linked-communities" aria-busy={loading}>
    <SpaceExplainer glyph="community" title={t("spaces.communitiesTitle")}
      action={api && canCreateGroups() ? <button className="button primary" type="button" onClick={() => setCreating(true)}>
        <Icon name="people" width={18} height={18} /> {t("groups.startCommunity")}
      </button> : undefined}>
      {t("spaces.communitiesExplainer")}
    </SpaceExplainer>
    {error && <p role="alert">{t("groups.communityListError")}</p>}
    {!loading && !error && !links.length && <p>{t("groups.communityLinksEmpty")}</p>}
    {links.map(link => REFINED && link.approved !== false ? <ItemCard key={link.id} title={link.title} openLabel={t("events.viewTitle", { title: link.title })} onOpen={() => setOpened(link.id)}
      picture={<TypePicture type={pictureType(space)} />} meta={link.official ? t("groups.communityOfficial") : undefined}
      action={managing ? <button className="button outline" type="button" onClick={() => void changeLink(link.id, false)}>{t("groups.communityRemoveLink")}</button> : undefined}>
      {link.description ? <p>{link.description}</p> : null}
    </ItemCard> : <article key={link.id}>
      {link.approved === false ? <strong>{link.title}</strong> :
        <button className="button outline" type="button" onClick={() => setOpened(link.id)}>{link.title}</button>}
      {link.official && <small>{t("groups.communityOfficial")}</small>}
      {link.description && <p>{link.description}</p>}
      {managing && <>
        {link.approved === false && <button className="button outline" type="button" onClick={() => void changeLink(link.id, true)}>{t("groups.communityApproveLink")}</button>}
        <button className="button outline" type="button" onClick={() => void changeLink(link.id, false)}>{t("groups.communityRemoveLink")}</button>
      </>}
    </article>)}
    {api && creating && <CommunityCreateSheet spaces={spaces} initialSpace={space.id} onCreate={api.create}
      onClose={() => setCreating(false)} onCreated={result => {
        setCreating(false);
        void refresh();
        setOpened(result.id);
      }} />}
    {opened && <CommunityDetailSheet id={opened} channels={demo.conversations.filter(chat => chat.community?.id === opened)}
      onClose={() => setOpened(undefined)} onChannel={channelId => {
        setOpened(undefined);
        onCreated({ id: opened, channelId });
      }} />}
  </section>;
}
