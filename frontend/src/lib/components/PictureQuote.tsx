/**
 * The quoted profile picture of a reply (docs/specs/profile-picture-history.md): in the composer
 * ("Replying to Ana’s profile picture", ✕ drops it) and above the text of the sent bubble ("Replied
 * to your profile picture" in the owner's copy). The small picture is the one the viewer may see
 * now; a deleted or hidden picture shows "Profile picture no longer available".
 * Apple: the quote views in ProfilePictureCarouselViews.swift.
 */
import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import type { PictureReply, ProfilePicture } from "#lib/backend/types";
import { unavailablePicture } from "#lib/picture-reply";
import { t } from "#lib/i18n";
import "./PictureQuote.css";

/** Lists by owner for a minute, so a chat full of replies asks once. */
const lists = new Map<string, { at: number; list: Promise<ProfilePicture[]> }>();
function picturesOf(owner: string) {
  const known = lists.get(owner);
  if (known && Date.now() - known.at < 60_000) return known.list;
  const list = backend().profilePictures?.list(owner).catch(() => []) ?? Promise.resolve([]);
  lists.set(owner, { at: Date.now(), list });
  return list;
}

function usePictureThumb(reply: PictureReply) {
  const [state, setState] = useState<{ url: string | null; done: boolean }>({ url: null, done: false });
  useEffect(() => {
    let live = true;
    setState({ url: null, done: false });
    void (async () => {
      const picture = (await picturesOf(reply.owner)).find((p) => p.id === reply.picture);
      const url = picture ? await backend().profilePictures?.image(reply.owner, picture, "small").catch(() => null) : null;
      if (live) setState({ url: url ?? null, done: true });
    })();
    return () => { live = false; };
  }, [reply.owner, reply.picture]);
  return state;
}

export default function PictureQuote({ reply, label, onDismiss, onOpen }: {
  reply: PictureReply;
  label: string;
  onDismiss?: () => void;
  onOpen?: () => void;
}) {
  const { url, done } = usePictureThumb(reply);
  const gone = done && !url;
  const body = (
    <>
      {url ? <img className="pq-thumb" src={url} alt="" data-component="PictureQuote" />
        : <span className="pq-thumb pq-empty" aria-hidden="true" data-component="PictureQuote" />}
      <span className="pq-text" data-component="PictureQuote">
        <strong data-component="PictureQuote">{label}</strong>
        {gone ? <span data-component="PictureQuote">{unavailablePicture()}</span> : null}
      </span>
    </>
  );
  return (
    <div className="picture-quote" data-component="PictureQuote" data-gone={gone || undefined} data-testid="picture-quote">
      {onOpen && !gone ? <button type="button" className="pq-open" onClick={onOpen} data-component="PictureQuote">{body}</button> : body}
      {onDismiss ? <button type="button" className="pq-dismiss" aria-label={t("pictures.removeQuote")} onClick={onDismiss} data-component="PictureQuote">×</button> : null}
    </div>
  );
}
