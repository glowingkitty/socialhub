import { LogIn, Recover } from "../backend/AccountGate";
import { t } from "#lib/i18n";

export default function AccountLoginPreview({ recover }: { recover: boolean }) {
  return (
    <dialog className="ag-card ag-guest-dialog" open>
      <h2>{recover ? t("onboarding.recoverTitle") : t("onboarding.logIn")}</h2>
      {recover ? <Recover initialEmail="ari@example.org" onBack={() => {}} /> : <LogIn />}
    </dialog>
  );
}
