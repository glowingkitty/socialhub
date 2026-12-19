import { congressEvents } from "#lib/conference-schedule";
import { DEFAULT_SETTINGS } from "#lib/checkins";
import { spaces } from "#lib/fixtures";

const action = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

export default {
  target: { kind: "event", event: congressEvents[0] }, settings: DEFAULT_SETTINGS, busy: false,
  onClose: action("close"), onCheckIn: action("check-in"),
};
export const variants = {
  /** The first space check-in asks who to tell, Nobody preselected. */
  spaceFirst: { target: { kind: "space", space: spaces[0] } },
  /** Later ones use the saved default. */
  spaceLater: { target: { kind: "space", space: spaces[0] }, settings: { ...DEFAULT_SETTINGS, asked: true } },
};
