import type { PlanWelcomeSheetProps } from "./PlanWelcomeSheet";

const props: PlanWelcomeSheetProps = {
  price: "€3", // i18n-ignore: formatted price fixture
  onOk: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "welcome seen" })),
};
export default props;
