import { demoSecurity } from "../demo-security";
import type { SecurityBackend } from "../backend/types";

const account: SecurityBackend = { ...demoSecurity, mode: () => "account" };
export default { security: account };
export const variants = {
  demo: { security: demoSecurity },
  guest: { security: { ...demoSecurity, mode: () => "guest" } },
};
