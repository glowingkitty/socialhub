import { demoSecurity } from "../demo-security";

export default { view: "card", security: demoSecurity };
export const variants = {
  dialog: { view: "dialog" },
  recoveryPrompt: { view: "recovery-prompt" },
  signOut: { view: "sign-out" },
  recoveryKey: { view: "recovery-key" },
};
