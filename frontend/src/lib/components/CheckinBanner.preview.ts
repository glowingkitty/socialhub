import { congressEvents } from "#lib/conference-schedule";
import { spaces } from "#lib/fixtures";

const action = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

export default { banner: { kind: "event", event: congressEvents[0] }, onCheckIn: action("check-in"), onNotNow: action("not-now") };
export const variants = {
  space: { banner: { kind: "space", space: spaces[0] } },
};
