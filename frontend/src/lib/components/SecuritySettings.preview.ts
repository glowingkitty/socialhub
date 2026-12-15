import { demoSecurity } from "../demo-security";
import type { SecurityBackend } from "../backend/types";

const account: SecurityBackend = { ...demoSecurity, mode: () => "account" };
export default { security: account };
export const variants = {
  demo: { security: demoSecurity },
  passkeys: { security: {
    ...demoSecurity,
    passkeys: async () => [{ id: "demo-passkey", name: null }],
  } satisfies SecurityBackend },
  guest: { security: { ...demoSecurity, mode: () => "guest" } },
};
