/** "Six people is a big group": whoever has no Plus wants one more than their group may hold. */
import { t } from "#lib/i18n";
import { planLimits } from "#lib/plan-limits";
import { useStore } from "#lib/store";
import LimitSheet from "./LimitSheet";
import { usePlusOffer } from "./usePlusOffer";

export default function GroupLimitSheet({ onClose }: { onClose: () => void }) {
  useStore();
  const offer = usePlusOffer();
  const { groupMembers = 5, plusGroupMembers = 50 } = planLimits.value;
  return <LimitSheet title={t("groups.limitTitle")} note={t("groups.limitNote", { count: groupMembers })}
    free={{ icon: "users-round", title: t("groups.limitFree", { count: groupMembers }), note: t("groups.limitFreeNote"), onSelect: onClose }}
    plus={{ icon: "sparkles", title: t("groups.limitPlus", { count: plusGroupMembers }), note: t("groups.limitPlusNote") }}
    {...offer} onClose={onClose} />;
}
