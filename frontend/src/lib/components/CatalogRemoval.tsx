import { useId, useState } from "react";
import { backend } from "#lib/backend";
import type { RemovalTarget } from "#lib/backend/types";
import { t } from "#lib/i18n";
import Modal from "#lib/Modal";
import ActionIcon from "./ActionIcon";
import RemovalRequestForm from "./RemovalRequestForm";
import "./CatalogRemoval.css";

export default function CatalogRemoval({ target }: { target: RemovalTarget }) {
  const [showing, setShowing] = useState(false);
  const id = useId();
  const photo = target.kind === "space_photo";
  const label = t(photo ? "requests.removePhoto" : "requests.catalogRemoval");
  // A quiet "Request removal" link that opens the form directly (no generic Options menu).
  return <>
    <button className={photo ? "button outline catalog-removal-row" : "catalog-removal-link"} type="button"
      aria-haspopup="dialog" aria-expanded={showing} onClick={() => setShowing(true)}>
      <ActionIcon name="report" size={photo ? 20 : 16} /> {label}
    </button>
    {showing && <Modal className="catalog-removal-dialog" aria-labelledby={id} onClose={() => setShowing(false)}>
      <div className="catalog-removal-header">
        <h2 id={id}>{label}</h2>
        <button className="button outline" type="button" onClick={() => setShowing(false)}>{t("common.close")}</button>
      </div>
      <RemovalRequestForm target={target} submit={backend().removalRequest} />
    </Modal>}
  </>;
}
