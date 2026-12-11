import { t, useLanguage } from "#lib/i18n";
import "./BrowserAppNotice.css";

export interface BrowserAppNoticeProps {
  kind: "install" | "update";
  onAction: () => void;
  onDismiss: () => void;
}

export default function BrowserAppNotice({ kind, onAction, onDismiss }: BrowserAppNoticeProps) {
  useLanguage();
  const update = kind === "update";
  return (
    <section className="browser-app-notice" aria-label={update ? t("pwa.update") : t("pwa.installTitle")}>
      <p role="status">{update ? t("pwa.updateBody") : t("pwa.installBody")}</p>
      <div className="browser-app-notice-actions">
        <button type="button" className="button secondary" onClick={onDismiss}>{t("shell.later")}</button>
        <button type="button" className="button primary" onClick={onAction}>{update ? t("shell.reload") : t("pwa.install")}</button>
      </div>
    </section>
  );
}
