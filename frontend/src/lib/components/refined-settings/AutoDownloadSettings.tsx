/**
 * Settings → Storage → Auto-download (docs/specs/media-sync.md "1."): per type, separately for
 * Wi-Fi and mobile data, whether media load by themselves. Defaults come from the core
 * (`media_policy`); the choices are kept in this browser. One row per type with its current
 * setting; its two switches open in a sheet. The fixed rules (big files, unknown senders) are
 * under "Learn more" (owner, 23 Dec 2026: readable at a glance). Apple: `StorageSettingsView.swift`.
 */
import { AUTO_DOWNLOAD_TYPES, type AutoDownloadSettings, type AutoDownloadType } from "#lib/media-sync";
import { t } from "#lib/i18n";
import SettingsGlyph, { type SettingsGlyphName } from "../SettingsGlyph";
import { SettingsSection, SettingsSheetRow, SettingsSwitchRow } from "../SettingsRow";

export interface AutoDownloadSettingsProps {
  settings: AutoDownloadSettings;
  onChange: (type: AutoDownloadType, network: "wifi" | "cellular", on: boolean) => void;
}

const NETWORKS = [
  { id: "wifi", labelKey: "settings.networkWifi", phraseKey: "settings.autoDownloadOnWifi", icon: "wifi" },
  { id: "cellular", labelKey: "settings.networkCellular", phraseKey: "settings.autoDownloadOnCellular", icon: "cellular" },
] as const;
const ICONS: Record<AutoDownloadType, SettingsGlyphName> = { voice: "mic", photo: "photo", video: "video", file: "file" };

/** "Always", "Wi-Fi only", "Mobile data only", "Never". */
export function autoDownloadSummary(on: { wifi: boolean; cellular: boolean }) {
  if (on.wifi && on.cellular) return t("settings.psAutoAlways");
  if (on.wifi) return t("settings.psAutoWifi");
  if (on.cellular) return t("settings.psAutoCellular");
  return t("settings.psAutoNever");
}

export default function AutoDownloadSettings({ settings, onChange }: AutoDownloadSettingsProps) {
  return (
    <SettingsSection icon="download" title={t("settings.autoDownload")} testId="auto-download" more={[
      { label: t("settings.psAutoBigFiles"), text: t("settings.bigFileNote") },
      { label: t("settings.psAutoStrangers"), text: t("settings.unknownSenderNote") },
      { label: t("settings.psAutoKept"), text: t("settings.choicesNoteWeb") },
    ]}>
      {AUTO_DOWNLOAD_TYPES.map(({ id, labelKey }) => (
        <SettingsSheetRow key={id} icon={<SettingsGlyph name={ICONS[id]} />} label={t(labelKey)} value={autoDownloadSummary(settings[id])}
          testId={`auto-download-${id}`}>
          {() => <div className="settings-rows" data-grouped="">
            {NETWORKS.map((network) => (
              <SettingsSwitchRow key={network.id} icon={<SettingsGlyph name={network.icon} />} label={t(network.labelKey)}
                name={t(network.phraseKey, { type: t(labelKey) })} checked={settings[id][network.id]}
                testId={`auto-download-${id}-${network.id}`} onChange={(on) => onChange(id, network.id, on)} />
            ))}
          </div>}
        </SettingsSheetRow>
      ))}
    </SettingsSection>
  );
}
