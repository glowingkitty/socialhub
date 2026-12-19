import { t } from "#lib/i18n";
import type { EventItem } from "#lib/types";
import "./ImportedFooter.css";

/** On every imported event: where the data comes from and where to change it (no claiming). */
export default function ImportedFooter({ event }: { event: EventItem }) {
  if (!event.imported) return null;
  const url = event.imported.pageUrl ?? event.listingSource?.url;
  return (
    <footer className="imported-footer" data-testid="imported-footer" data-component="ImportedFooter">
      <p>{t("events.importedFooter")}</p>
      {url && <a href={url} target="_blank" rel="noopener noreferrer">{t("events.openAtSource")}</a>}
    </footer>
  );
}
