import { useState, type ReactNode } from "react";
import { API_URL } from "#lib/backend/mode";
import { t } from "#lib/i18n";
import type { SpacePhoto } from "#lib/types";
import CatalogRemoval from "./CatalogRemoval";
import "./SpacePhotos.css";

export const spacePhotoUrl = (photo: SpacePhoto) => `${API_URL}/public/space-photos/${encodeURIComponent(photo.id)}`;

export default function SpacePhotos({ title, photos, fallback }: { title: string; photos: SpacePhoto[]; fallback?: ReactNode }) {
  const [failed, setFailed] = useState<string[]>([]);
  if (photos.every(photo => failed.includes(photo.id))) return fallback ?? null;
  return <div className="space-photos">
    {photos.map(photo => failed.includes(photo.id) ? null : <figure key={photo.id}>
      <img src={spacePhotoUrl(photo)} alt={t("requests.catalogPhoto", { title })} decoding="async"
        onError={() => setFailed(ids => [...ids, photo.id])} />
      <figcaption>
        <details>
          <summary>{t("requests.photoCredits")}</summary>
          <p>{photo.attribution} <a href={photo.source_url} target="_blank" rel="noreferrer">{t("requests.photoCredits")}</a>
            {photo.licence_url && <> · <a href={photo.licence_url} target="_blank" rel="noreferrer">{photo.licence}</a></>}
          </p>
          <CatalogRemoval target={{ kind: "space_photo", id: photo.id }} />
        </details>
      </figcaption>
    </figure>)}
  </div>;
}
