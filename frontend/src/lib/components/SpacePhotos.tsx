import { useState, type ReactNode } from "react";
import { API_URL } from "#lib/backend/mode";
import { t } from "#lib/i18n";
import type { SpacePhoto } from "#lib/types";
import CatalogRemoval from "./CatalogRemoval";
import "./SpacePhotos.css";

export const spacePhotoUrl = (photo: SpacePhoto) => `${API_URL}/public/space-photos/${encodeURIComponent(photo.id)}`;

export default function SpacePhotos({ title, photos, fallback }: { title: string; photos: SpacePhoto[]; fallback?: ReactNode }) {
  const [failed, setFailed] = useState<string[]>([]);
  const [selected, setSelected] = useState(0);
  const available = photos.filter(photo => !failed.includes(photo.id));
  const index = Math.min(selected, available.length - 1);
  const photo = available[index];
  if (!photo) return fallback ?? null;
  function page(delta: number) {
    setSelected((index + delta + available.length) % available.length);
  }
  return <figure className="space-photos" key={photo.id}>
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
      {available.length > 1 && <div className="space-photo-controls">
        <button type="button" className="button outline" aria-label={t("common.back")} onClick={() => page(-1)}>‹</button>
        <button type="button" className="button outline" aria-label={t("common.next")} onClick={() => page(1)}>›</button>
      </div>}
    </figcaption>
  </figure>;
}
