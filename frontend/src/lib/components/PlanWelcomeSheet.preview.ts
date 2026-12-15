import type { PlanWelcomeSheetProps } from "./PlanWelcomeSheet";

const action = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const props: PlanWelcomeSheetProps = {
  until: "2027-01-13T12:00:00Z",
  price: { month: 300, year: 3000 },
  currency: "EUR",
  onOk: () => action("welcome seen"),
  onSeePlans: () => action("see plans"),
};
export default props;
export const variants = {
  missingPrice: { ...props, price: undefined, currency: undefined },
};
