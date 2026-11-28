import { events, me, people, spaces } from "#lib/fixtures";
import { aroundYouPicks } from "./AroundYou";

const action = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const picks = aroundYouPicks({ me, people, events, spaces, city: "Berlin" }, 0);

export default { ...picks, onPerson: action, onEvent: action, onSpace: action };
export const variants = {
  /** Sub-rows without items are left out. */
  peopleOnly: { events: [], spaces: [] },
  dummy: { dummy: true },
};
