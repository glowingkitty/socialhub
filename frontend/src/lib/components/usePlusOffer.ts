/** "Sign up for Plus" from a limit: guests sign up first, everybody else goes on to payment. */
import { useState } from "react";
import { t } from "#lib/i18n";
import { friendlyError } from "#lib/backend/errors";
import { useGuestAccount } from "#lib/backend/guest";
import { money } from "#lib/billing";
import { payForPlus } from "#lib/plus-payment";

export function usePlusOffer() {
  const guestAccount = useGuestAccount();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  function onPlus() {
    if (guestAccount) return guestAccount("signup", { plus: true });
    setBusy(true);
    setError(null);
    payForPlus().catch((failure) => { setError(friendlyError(failure, t("settings.plansError"))); setBusy(false); });
  }
  return { onPlus, busy, error, price: t("billing.keepSafePrice", { price: money(300, "eur") }) };
}
