import type { ComponentProps } from "react";
import type ContactInviteChooser from "./ContactInviteChooser";

const base: ComponentProps<typeof ContactInviteChooser> = {
  contact: { id: "imported-contact", phone: "+49 151 5550101" },
  notify: () => {},
  onClose: () => {},
};

export default base;
export const variants = {
  live: { ...base, prepare: async () => "https://socialhub.example/i#demo", revoke: async () => {} },
  shareOnly: { ...base, contact: { ...base.contact, phone: "" } },
};
