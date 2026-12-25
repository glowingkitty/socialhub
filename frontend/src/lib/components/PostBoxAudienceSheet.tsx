import { t } from "#lib/i18n";
import type { PublishAudience } from "#lib/backend/types";
import BottomSheet from "./BottomSheet";
import { AUDIENCE_ICONS, PostBoxChoices, byReach, type PostBoxAudience } from "./PostBox";
import { StripesArt } from "./SheetArt";

/** "Who can see it?": opened where the box has no room for its three audience buttons. */
export default function PostBoxAudienceSheet({ audiences, audience, note, onAudience, onClose }: {
  audiences: PostBoxAudience[]; audience: PublishAudience; note?: string; onAudience: (value: PublishAudience) => void; onClose: () => void;
}) {
  return <BottomSheet heading={t("composer.audienceQuestion")} picture={<StripesArt />} tint="#177a80" onClose={onClose} data-component="PostBoxAudienceSheet">
    <PostBoxChoices label={t("composer.audienceQuestion")} choices={byReach(audiences).map(({ value, label, paused }) => ({
      key: value, icon: AUDIENCE_ICONS[value], filled: value === "close", label, on: audience === value, disabled: paused,
      choose: () => { onAudience(value); onClose(); },
    }))} />
    {note && <p className="composer-status post-box-sheet-note">{note}</p>}
  </BottomSheet>;
}
