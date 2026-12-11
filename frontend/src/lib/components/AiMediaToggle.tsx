import { aiFilter, setHideAiMedia } from "#lib/ai-filter";
import { useStore } from "#lib/store";
import { t } from "#lib/i18n";

/** The Posts filter's "Hide AI-generated media" switch (lib/ai-filter.ts). */
export default function AiMediaToggle() {
  useStore();
  return (
    <label className="ai-media-toggle" data-component="AiMediaToggle">
      <input type="checkbox" role="switch" checked={aiFilter.hide}
        onChange={(event) => setHideAiMedia(event.currentTarget.checked)} />
      <span>{t("posts.hideAiMedia")}</span>
    </label>
  );
}
