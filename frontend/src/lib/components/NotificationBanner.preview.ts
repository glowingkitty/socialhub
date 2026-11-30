import type { Banner } from "#lib/notifications";

const list: Banner[] = [
  { id: "preview-request", kind: "request", title: "river_jo says you’ve met", body: "Tap to see the request in People" },
  { id: "preview-message", kind: "message", title: "mika_42", body: "See you at the repair café tomorrow?" },
];
export default { list };
export const variants = {
  request: { list: [list[0]] },
  accepted: { list: [{ id: "preview-accepted", kind: "accepted", title: "river_jo accepted your request", body: "You can chat now" }] },
  stack: { list: [...list, { id: "preview-accepted", kind: "accepted", title: "sam accepted your request" }] },
};
