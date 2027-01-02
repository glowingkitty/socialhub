import type { PlusEndedSheetProps } from "./PlusEndedSheet";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const props: PlusEndedSheetProps = {
  devices: [
    { id: "a", label: "iPhone", current: true, last_seen_at: new Date().toISOString() },
    { id: "b", label: "Mac", current: false, last_seen_at: new Date(Date.now() - 86_400_000).toISOString() },
    { id: "c", label: "Browser on Windows", current: false, last_seen_at: new Date(Date.now() - 40 * 86_400_000).toISOString() }, // i18n-ignore: preview fixture
  ],
  hadPlus: true,
  price: "€3 a month, stop any time", // i18n-ignore: preview fixture
  onPlus: () => action("plus"),
  onDevice: (device) => action(device.id),
  onHistory: () => action("history"),
  onClose: () => action("close"),
};
export default props;
