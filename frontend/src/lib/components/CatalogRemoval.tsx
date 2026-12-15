import { useId, useState } from "react";
import { backend } from "#lib/backend";
import type { RemovalTarget } from "#lib/backend/types";
import { t } from "#lib/i18n";
import Modal from "#lib/Modal";
import ActionIcon from "./ActionIcon";
import GatheringAction from "./GatheringAction";
import RemovalRequestForm from "./RemovalRequestForm";
import "./CatalogRemoval.css";

export default function CatalogRemoval({ target }: { target: RemovalTarget }) {
  const [showing, setShowing] = useState<"menu" | "form" | null>(null);
  const id = useId();
  const photo = target.kind === "space_photo";
  const label = t(photo ? "requests.removePhoto" : "requests.catalogRemoval");
  return <>
    {photo
      ? <button className="button outline catalog-removal-row" type="button" onClick={() => setShowing("form")}>
        <ActionIcon name="report" /> {label}
      </button>
      : <GatheringAction icon="more" label={t("requests.catalogOptions")} aria-expanded={showing !== null}
          aria-haspopup="dialog" onClick={() => setShowing("menu")} />}
    {showing && <Modal className="catalog-removal-dialog" aria-labelledby={id} onClose={() => setShowing(null)}>
      <div className="catalog-removal-header">
        <h2 id={id}>{showing === "menu" ? t("requests.catalogOptions") : label}</h2>
        <button className="button outline" type="button" onClick={() => setShowing(null)}>{t("common.close")}</button>
      </div>
      {showing === "menu"
        ? <button className="button outline catalog-removal-row" type="button" onClick={() => setShowing("form")}>
          <ActionIcon name="report" /> {label}
        </button>
        : <RemovalRequestForm target={target} submit={backend().removalRequest} />}
    </Modal>}
  </>;
}
