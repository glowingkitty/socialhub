import type { PlansOverviewProps } from "./PlansOverview";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const props: PlansOverviewProps = {
  price: { month: 300, year: 3000 },
  currency: "eur",
  fileDeletion: "limit",
  busy: false,
  error: null,
  onBack: () => action("back"),
  onGuest: () => action("guest"),
  onPlus: () => action("plus"),
};
export default props;
export const layout = "fill";
export const variants: Record<string, PlansOverviewProps> = {
  delivered: { ...props, fileDeletion: "delivered" },
  opening: { ...props, busy: true },
  failed: { ...props, error: "That didn’t work. Try again in a moment." }, // i18n-ignore: preview fixture
};
