import { useEffect, useState } from "react";
import { t } from "#lib/i18n";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSheetRow } from "../SettingsRow";
import { formatNumber } from "#lib/i18n/format";
import { removeSmallModel, smallModels, storedSmallModelBytes, watchSmallModels, type SmallModel } from "#lib/on-device-models";

const labels = {
  whistle: "settings.modelWhistle",
  face: "settings.modelFace",
  moderator: "settings.modelModerator",
  vad: "settings.modelVad",
  yunet: "settings.modelYuNet",
} as const;
const ids = Object.keys(smallModels) as SmallModel[];

export default function DownloadedModels() {
  const [models, setModels] = useState<{ id: SmallModel; bytes: number }[]>([]);
  const [removing, setRemoving] = useState<SmallModel>();
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let revision = 0;
    const refresh = async () => {
      const current = ++revision;
      const installed = await Promise.all(ids.map(async id => ({ id, bytes: await storedSmallModelBytes(id) })));
      if (revision === current) setModels(installed.filter(model => model.bytes > 0));
    };
    void refresh();
    const unsubscribe = watchSmallModels(() => void refresh());
    return () => { revision++; unsubscribe(); };
  }, []);

  async function remove(id: SmallModel) {
    setFailed(false);
    setRemoving(id);
    try { await removeSmallModel(id); }
    catch { setFailed(true); }
    finally { setRemoving(undefined); }
  }

  // A row with the count; the models and their sizes open in a sheet (owner, 23 Dec 2026).
  return (
    <SettingsSheetRow icon={<SettingsGlyph name="chip" />} label={t("settings.downloadedModels")} testId="downloaded-models-row"
      value={models.length ? String(models.length) : t("settings.psNone")}>
      {() => <section className="storage-settings" aria-label={t("settings.downloadedModels")} data-component="DownloadedModels">
        {models.length > 0 ? (
          <ul className="storage-files" data-component="DownloadedModels">
            {models.map(({ id, bytes }) => (
              <li key={id} data-component="DownloadedModels">
                <span className="storage-name" data-component="DownloadedModels">
                  <strong data-component="DownloadedModels">{t(labels[id])}</strong>
                  <small data-component="DownloadedModels">{t("settings.downloadedModelSize", { size: formatNumber(bytes / 1e6, { maximumFractionDigits: 2 }) })}</small>
                </span>
                <button type="button" className="storage-delete" data-component="DownloadedModels" disabled={removing !== undefined}
                  onClick={() => void remove(id)} aria-label={t("settings.deleteModelNamed", { model: t(labels[id]) })}>
                  {t("common.delete")}
                </button>
              </li>
            ))}
          </ul>
        ) : <p className="note" data-component="DownloadedModels">{t("settings.psModelsNone")}</p>}
        {failed && <p role="status">{t("settings.deleteModelFailed")}</p>}
      </section>}
    </SettingsSheetRow>
  );
}
