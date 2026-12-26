import type { AppLockPinSheetProps } from "./AppLockPinSheet";
import { t } from "#lib/i18n";

const base: AppLockPinSheetProps = { after: 0, onClose: () => {} };
/** Turning lockdown on: why a code is asked for, no "Lock after". */
export default { ...base, lead: t("privacy.lockdownCodeLead") } satisfies AppLockPinSheetProps;
export const variants = { settings: { ...base, after: 300, onAfter: () => {} } satisfies AppLockPinSheetProps };
