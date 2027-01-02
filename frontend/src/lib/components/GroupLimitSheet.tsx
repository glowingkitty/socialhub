/** "Six people is a big group": whoever has no Plus wants one more than their group may hold. */
import { useState } from "react";
import { t } from "#lib/i18n";
import { friendlyError } from "#lib/backend/errors";
import { useGuestAccount } from "#lib/backend/guest";
import { money } from "#lib/billing";
import { planLimits } from "#lib/plan-limits";
import { payForPlus } from "#lib/plus-payment";
import { useStore } from "#lib/store";
import LimitSheet from "./LimitSheet";

export default function GroupLimitSheet({ onClose }: { onClose: () => void }) {
  useStore();
  const guestAccount = useGuestAccount();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const { groupMembers = 5, plusGroupMembers = 50 } = planLimits.value;
  function plus() {
    if (guestAccount) return guestAccount("signup", { plus: true });
    setBusy(true);
    setError(null);
    payForPlus().catch((failure) => { setError(friendlyError(failure, t("settings.plansError"))); setBusy(false); });
  }
  return <LimitSheet title={t("groups.limitTitle")} note={t("groups.limitNote", { count: groupMembers })}
    free={{ icon: "users-round", title: t("groups.limitFree", { count: groupMembers }), note: t("groups.limitFreeNote"), onSelect: onClose }}
    plus={{ icon: "sparkles", title: t("groups.limitPlus", { count: plusGroupMembers }), note: t("groups.limitPlusNote") }}
    price={t("billing.keepSafePrice", { price: money(300, "eur") })} busy={busy} error={error} onPlus={plus} onClose={onClose} />;
}
