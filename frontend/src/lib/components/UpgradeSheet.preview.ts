import { fixtureBilling } from "#lib/billing";
import type { UpgradeSheetProps } from "./UpgradeSheet";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const base = fixtureBilling("free");
const catalog = { ...base.catalog, available: true };
const props: UpgradeSheetProps = {
  request: { kind: "plan", reason: "post" },
  catalog,
  interval: "month",
  busy: false,
  error: null,
  onInterval: (interval) => action(`interval ${interval}`),
  plan: "plus",
  onPlan: (plan) => action(`plan ${plan}`),
  onContinue: () => action("continue"),
  onClose: () => action("close"),
};
export default props;
export const variants: Record<string, UpgradeSheetProps> = {
  yearly: { ...props, interval: "year" },
  pro: { ...props, plan: "pro" },
  event: { ...props, request: { kind: "plan", reason: "event" } },
  project: { ...props, request: { kind: "plan", reason: "project" } },
  community: { ...props, request: { kind: "plan", reason: "community" } },
  generic: { ...props, request: { kind: "plan" } },
  horizon: { ...props, request: { kind: "horizon", days: 92 }, plan: "pro" },
  opening: { ...props, busy: true },
  unavailable: { ...props, catalog: base.catalog },
  loading: { ...props, catalog: null },
};
