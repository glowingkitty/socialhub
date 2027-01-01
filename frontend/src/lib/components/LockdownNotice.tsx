/**
 * "Not in lockdown mode" (docs/specs/lockdown.md LD-20): the short sheet when someone in lockdown
 * tries what lockdown rules out, with one line why. Opened by `refusedInLockdown` (lib/lockdown.ts).
 */
import { t, useLanguage } from "#lib/i18n";
import { lockdownNotice, type LockdownReason } from "#lib/lockdown";
import { useStore } from "#lib/store";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import type { LucideName } from "./Lucide";
import { IconArt, LOCKDOWN_TINT } from "./SheetArt";
import "./LockdownSheet.css";

const REASONS: Record<LockdownReason, [LucideName, () => string]> = {
  comment: ["message-circle", () => t("privacy.lockdownNoComment")],
  like: ["heart", () => t("privacy.lockdownNoLike")],
  picture: ["heart", () => t("privacy.lockdownNoPictureLike")],
  post: ["globe", () => t("privacy.lockdownNoPost")],
  project: ["folder-x", () => t("privacy.lockdownNoProject")],
  request: ["message-circle", () => t("privacy.lockdownNoRequest")],
};

export default function LockdownNotice({ reason, onClose }: { reason: LockdownReason; onClose: () => void }) {
  useLanguage();
  const [icon, why] = REASONS[reason];
  return <BottomSheet className="lockdown-sheet" heading={t("privacy.lockdownNoTitle")} note={why()} picture={<IconArt name={icon} />} tint={LOCKDOWN_TINT} onClose={onClose} data-component="LockdownNotice">
    <div className="lockdown-body"><MainButton icon="check" label={t("posts.gotIt")} onClick={onClose} /></div>
  </BottomSheet>;
}

/** Shows the sheet for the whole app. */
export function LockdownNoticeHost() {
  useStore();
  const { reason } = lockdownNotice;
  return reason ? <LockdownNotice key={reason} reason={reason} onClose={() => { lockdownNotice.reason = null; }} /> : null;
}
