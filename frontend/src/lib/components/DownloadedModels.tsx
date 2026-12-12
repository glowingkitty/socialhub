import { useEffect, useState } from "react";
import { t } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import { removeSmallModel, smallModels, storedSmallModelBytes, watchSmallModels, type SmallModel } from "#lib/on-device-models";
import ReadAloudStorage from "./ReadAloudStorage";

const labels = {
  whistle: "settings.modelWhistle",
  face: "settings.modelFace",
  moderator: "settings.modelModerator",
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

  return (
    <section className="storage-settings" aria-labelledby="downloaded-models-title" data-component="DownloadedModels">
      <h4 id="downloaded-models-title" data-component="DownloadedModels">{t("settings.downloadedModels")}</h4>
      {models.length > 0 && (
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
      )}
      {failed && <p role="status">{t("settings.deleteModelFailed")}</p>}
      <ReadAloudStorage />
    </section>
  );
}
