/**
 * Settings → Storage & data → Auto-download (docs/specs/media-sync.md "1."): per type, separately
 * for Wi-Fi and mobile data, whether media load by themselves. Defaults come from the core
 * (`media_policy`); the choices are kept in this browser. The fixed rules (big files, unknown
 * senders) are stated below the switches. Apple: `StorageSettingsView.swift`.
 */
import { AUTO_DOWNLOAD_TYPES, type AutoDownloadSettings, type AutoDownloadType } from "#lib/media-sync";
import "./StorageSettings.css";

export interface AutoDownloadSettingsProps {
  settings: AutoDownloadSettings;
  onChange: (type: AutoDownloadType, network: "wifi" | "cellular", on: boolean) => void;
}

const NETWORKS = [{ id: "wifi", label: "Wi-Fi", phrase: "on Wi-Fi" }, { id: "cellular", label: "Mobile data", phrase: "on mobile data" }] as const;

export default function AutoDownloadSettings({ settings, onChange }: AutoDownloadSettingsProps) {
  return (
    <section className="storage-settings auto-download" aria-labelledby="auto-download-title" data-component="AutoDownloadSettings">
      <h3 id="auto-download-title" data-component="AutoDownloadSettings">Auto-download</h3>
      <div className="auto-download-grid" role="table" aria-label="Auto-download" data-component="AutoDownloadSettings">
        <div className="auto-download-row head" role="row" data-component="AutoDownloadSettings">
          <span role="columnheader" data-component="AutoDownloadSettings"><span className="sr-only">Type</span></span>
          {NETWORKS.map(({ id, label }) => <span key={id} role="columnheader" data-component="AutoDownloadSettings">{label}</span>)}
        </div>
        {AUTO_DOWNLOAD_TYPES.map(({ id, label }) => (
          <div key={id} className="auto-download-row" role="row" data-component="AutoDownloadSettings">
            <span role="rowheader" data-component="AutoDownloadSettings">{label}</span>
            {NETWORKS.map((network) => (
              <span key={network.id} role="cell" data-component="AutoDownloadSettings">
                <input type="checkbox" role="switch" aria-label={`${label} ${network.phrase}`} checked={settings[id][network.id]}
                  onChange={(event) => onChange(id, network.id, event.currentTarget.checked)}
                  data-type={id} data-network={network.id} data-component="AutoDownloadSettings" />
              </span>
            ))}
          </div>
        ))}
      </div>
      <p className="note" data-component="AutoDownloadSettings">Files over 100 MB always wait for a tap.</p>
      <p className="note" data-component="AutoDownloadSettings">Media from people you haven’t accepted never downloads by itself.</p>
      <p className="note" data-component="AutoDownloadSettings">These choices are for this browser.</p>
    </section>
  );
}
