import { LogIn, Recover, SignUp } from "../backend/AccountGate";
import { t } from "#lib/i18n";

export default function AccountLoginPreview({ recover, plus }: { recover: boolean; plus?: boolean }) {
  return (
    <dialog className="ag-card ag-guest-dialog" open>
      <h2>{plus ? t("billing.plusSignUp") : recover ? t("onboarding.recoverTitle") : t("onboarding.logIn")}</h2>
      {plus ? <SignUp plus /> : recover ? <Recover initialEmail="ari@example.org" onBack={() => {}} /> : <LogIn />}
    </dialog>
  );
}
