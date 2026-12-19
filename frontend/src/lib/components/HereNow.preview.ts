import { people } from "#lib/fixtures";

const action = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const here = [{ ...people[1], met: true }, { ...people[0], met: true }, { ...people[6], met: false }, { ...people[2], met: false }];

export default {
  kind: "event", place: "40C3: Chaos Communication Congress", until: "2026-12-27T23:00:00Z", people: here, count: 5,
  onLeave: action("leave"), onOpen: action("open"),
};
export const variants = {
  empty: { people: [], count: 0 },
  space: { kind: "space", place: "The Open Studio", until: null, people: [{ ...people[1], met: true }], count: undefined, onLeave: undefined },
};
