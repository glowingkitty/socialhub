import type { ComponentProps } from "react";
import type InvitePrompt from "./InvitePrompt";

const base: ComponentProps<typeof InvitePrompt> = {
  fingerprint: "ae".repeat(32),
  state: { step: "consent", name: "Marco" },
  signedIn: true,
  connecting: false,
  close: () => {},
  connect: () => {},
};

export default base;
export const variants = {
  signup: { ...base, signedIn: false, openAccount: () => {} },
  connecting: { ...base, connecting: true },
  connected: { ...base, state: { step: "connected" } },
};
