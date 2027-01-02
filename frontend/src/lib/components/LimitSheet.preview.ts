import type { LimitSheetProps } from "./LimitSheet";
import { t } from "#lib/i18n";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const props: LimitSheetProps = {
  title: t("groups.limitTitle"), note: t("groups.limitNote", { count: 5 }),
  free: { icon: "users-round", title: t("groups.limitFree", { count: 5 }), note: t("groups.limitFreeNote"), onSelect: () => action("free") },
  plus: { icon: "sparkles", title: t("groups.limitPlus", { count: 50 }), note: t("groups.limitPlusNote") },
  price: "€3 a month, stop any time", // i18n-ignore: preview fixture
  onPlus: () => action("plus"), onClose: () => action("close"),
};
export default props;
