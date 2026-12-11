import type { ComponentProps } from "react";
import type PhotoConfirmation from "./PhotoConfirmation";

type Props = ComponentProps<typeof PhotoConfirmation>;
const props: Props = {
  own: false,
  confirmation: { state: "pending", prompt: "current-photo", local_check: "unverified" },
  onAnswer: async () => {},
};
export default props;
export const variants: Record<string, Props> = {
  "owner-not-confirmed": {
    own: true,
    confirmation: { state: "not_confirmed", prompt: null, local_check: "unverified" },
    onUpdate: () => {},
  },
  "owner-attested": {
    own: true,
    confirmation: { state: "verified", prompt: null, local_check: "attested" },
  },
};
