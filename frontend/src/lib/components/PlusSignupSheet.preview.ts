import type { PlusSignupSheetProps } from "./PlusSignupSheet";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const props: PlusSignupSheetProps = {
  view: "done",
  kept: { people: 3, chats: 2, notes: 1 },
  price: "€3 a month, stop any time", // i18n-ignore: preview fixture
  onRetry: () => action("retry"),
  onClose: () => action("close"),
};
export default props;
export const variants: Record<string, PlusSignupSheetProps> = {
  empty: { ...props, kept: { people: 0, chats: 0, notes: 0 } },
  opening: { ...props, view: "opening" },
  stopped: { ...props, view: "stopped" },
  unconfirmed: { ...props, view: "unconfirmed" },
};
