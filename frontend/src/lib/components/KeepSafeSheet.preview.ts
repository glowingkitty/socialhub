import type { KeepSafeSheetProps } from "./KeepSafeSheet";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const person = (id: string, name: string) => ({ id: `keep-safe-${id}`, name, avatar: "" });
const props: KeepSafeSheetProps = {
  people: [person("lena", "Lena Hoffmann"), person("ravi", "Ravi"), person("elif", "Elif Kaya")], // i18n-ignore: preview fixture
  price: 300,
  currency: "eur",
  onPlus: () => action("plus"),
  onClose: () => action("close"),
};
export default props;
export const variants: Record<string, KeepSafeSheetProps> = {
  copy: { ...props, onCopy: () => action("copy") },
  long: { ...props, people: [person("a", "Maximiliane-Charlotte"), person("b", "Konstantinos"), person("c", "Wilhelmina")] }, // i18n-ignore: preview fixture
};
