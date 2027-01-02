import type { DevicePausedProps } from "./PlusEndedSheet";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const props: DevicePausedProps = {
  price: "€3 a month, stop any time", // i18n-ignore: preview fixture
  onPlus: () => action("plus"),
  onHistory: () => action("history"),
  onUseHere: () => action("here"),
};
export default props;
