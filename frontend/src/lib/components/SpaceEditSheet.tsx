import { useId, useState, type FormEvent } from "react";
import BottomSheet from "./BottomSheet";
import { backend } from "#lib/backend";
import type { SpaceDetails } from "#lib/backend/types";
import { t } from "#lib/i18n";
import type { SpaceItem } from "#lib/types";
import Icon from "./Icon";
import "./CommunityCreateSheet.css";

export default function SpaceEditSheet({ space, onClose }: { space: SpaceItem; onClose: () => void }) {
  const titleId = useId();
  const [detail, setDetail] = useState<SpaceDetails>(() => ({
    title: space.title, category: space.category, description: space.description,
    address: space.address, city: space.city ?? "", hours: space.hours,
  }));
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(false);

  async function submit(event: FormEvent) {
    event.preventDefault();
    const update = backend().spaces?.update;
    if (!update || busy || !detail.title.trim()) return;
    setBusy(true);
    setError(false);
    try {
      await update(space.id, detail);
      onClose();
    } catch {
      setError(true);
    } finally {
      setBusy(false);
    }
  }

  return <BottomSheet aria-labelledby={titleId} className="community-create-sheet" onClose={() => { if (!busy) onClose(); }}>
    <header>
      <h2 id={titleId}>{t("spaces.editSpace")}</h2>
      <button type="button" className="utility-circle" aria-label={t("common.close")} onClick={onClose} disabled={busy}>
        <Icon name="close" width={18} height={18} />
      </button>
    </header>
    <form onSubmit={submit}>
      {([
        ["title", t("spaces.editName"), 200], ["category", t("spaces.editCategory"), 80],
        ["description", t("spaces.editDescription"), 4000], ["address", t("spaces.editAddress"), 300],
        ["city", t("spaces.editCity"), 120], ["hours", t("spaces.editHours"), 200],
      ] as const).map(([field, label, maxLength]) =>
        <label key={field}>{label}{field === "description"
          ? <textarea maxLength={maxLength} value={detail[field]} onChange={event => {
            const description = event.target.value;
            setDetail(current => ({ ...current, description }));
          }} />
          : <input maxLength={maxLength} required={field === "title"} value={detail[field]} onChange={event => {
            const value = event.target.value;
            setDetail(current => ({ ...current, [field]: value }));
          }} />}</label>)}
      {error && <p role="alert">{t("spaces.editSpaceFailed")}</p>}
      <button className="button primary" type="submit" disabled={busy || !detail.title.trim()}>{t("common.save")}</button>
    </form>
  </BottomSheet>;
}
