import type { ReactNode } from "react";
import Icon from "./Icon";
import "./MediaBadges.css";
import { t } from "#lib/i18n";

interface Props {
  /** The media (or, on a tile or card, any media of the post) is labelled AI generated. */
  ai?: boolean;
  /** Small grid tiles: the AI label is icon-only (it keeps its accessible name). */
  compact?: boolean;
  /** The other badges (video duration, photo count), stacked below the AI label. */
  children?: ReactNode;
}

/**
 * The badges in the top-right corner of a post's media (card, grid tile, viewer): one column,
 * the "AI generated" label first, then the video duration and the photo count.
 */
export default function MediaBadges({ ai, compact = false, children }: Props) {
  if (!ai && !children) return null;
  return (
    <span className="media-badges" data-component="MediaBadges">
      {ai ? <AiLabel compact={compact} /> : null}
      {children}
    </span>
  );
}

export function AiLabel({ compact = false, className = "" }: { compact?: boolean; className?: string }) {
  return (
    <span className={["media-ai", compact ? "icon-only" : "", className].filter(Boolean).join(" ")}
      data-media-badge="ai" title={t("posts.aiGenerated")} data-component="MediaBadges">
      <Icon name="ai" width={compact ? 16 : 15} height={compact ? 16 : 15} />
      <span className={compact ? "sr-only" : "media-ai-text"}>{t("posts.aiGenerated")}</span>
    </span>
  );
}
