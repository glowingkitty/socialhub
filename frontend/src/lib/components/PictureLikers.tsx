/**
 * "Liked by": who liked one of your profile pictures (only the owner sees this;
 * docs/specs/profile-picture-history.md). Apple: PictureLikedByPanel in ProfilePictureCarouselViews.swift.
 */
import { useEffect, useState } from "react";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import type { PictureLiker, ProfilePicture } from "#lib/backend/types";
import { personById } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import { t } from "#lib/i18n";

export default function PictureLikers({ picture, onClose }: { picture: ProfilePicture; onClose: () => void }) {
  const [likers, setLikers] = useState<PictureLiker[] | null>(null);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let live = true;
    void backend().profilePictures?.likes(picture.id).then((list) => { if (live) setLikers(list); }, () => { if (live) setFailed(true); });
    return () => { live = false; };
  }, [picture.id]);
  return (
    <Modal className="modal picture-likers" aria-label={t("pictures.likedBy")} onClose={onClose} data-component="PictureLikers">
      <header className="pl-head" data-component="PictureLikers">
        <h2 data-component="PictureLikers">{t("pictures.likedBy")}</h2>
        <button type="button" className="button outline" onClick={onClose} data-component="PictureLikers">{t("common.close")}</button>
      </header>
      {failed ? <p role="alert" data-component="PictureLikers">{t("pictures.likesFailed")}</p>
        : !likers ? <p role="status" data-component="PictureLikers">{t("common.loading")}</p>
        : !likers.length ? <p data-component="PictureLikers">{t("pictures.noLikes")}</p>
        : (
          <ul className="pl-list" data-component="PictureLikers">
            {likers.map((l) => {
              const person = personById(l.personId);
              const src = avatarSrc(person.id === l.personId ? person : { id: l.personId, name: l.name, avatar: "" });
              return (
                <li key={l.personId} data-component="PictureLikers">
                  {src ? <img src={src} alt="" width={36} height={36} data-component="PictureLikers" /> : <span className="pl-avatar" aria-hidden="true" />}
                  <span data-component="PictureLikers"><strong>{l.name}</strong>{l.handle ? <small>@{l.handle.replace(/^@/, "")}</small> : null}</span>
                </li>
              );
            })}
          </ul>
        )}
    </Modal>
  );
}
