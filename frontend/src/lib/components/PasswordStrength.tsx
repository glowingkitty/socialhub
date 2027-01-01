import { useEffect, useState } from "react";
import { REAL_BACKEND } from "#lib/backend";
import { core } from "#lib/backend/real";
import { t } from "#lib/i18n";

export async function passwordProblem(password: string): Promise<string | null> {
  if ([...password].length < 12) return t("onboarding.passwordStrengthShort");
  if (new TextEncoder().encode(password).length > 1024) return t("onboarding.passwordStrengthLong");
  if (!REAL_BACKEND) return null;
  const problem = await core<string | null>("password_problem", { password });
  switch (problem) {
    case "password_too_short": return t("onboarding.passwordStrengthShort");
    case "password_too_long": return t("onboarding.passwordStrengthLong");
    case "password_too_common": return t("onboarding.passwordStrengthCommon");
    default: return null;
  }
}

export default function PasswordStrength({ password }: { password: string }) {
  const [checked, setChecked] = useState<{ password: string; problem: string | null }>();
  useEffect(() => {
    if (!password) return;
    let active = true;
    const timer = setTimeout(() => {
      void passwordProblem(password).then((problem) => {
        if (active) setChecked({ password, problem });
      }, () => {});
    }, 120);
    return () => { active = false; clearTimeout(timer); };
  }, [password]);
  const result = checked?.password === password ? checked : undefined;
  return <p role="status">{!password ? t("onboarding.passwordStrengthShort")
    // The line keeps its height while checking: a button below it must not move under a tap.
    : result ? result.problem ?? t("onboarding.passwordStrengthReady") : "\u00a0"}</p>;
}
