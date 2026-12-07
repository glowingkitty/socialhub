import { callLockedReason } from "#lib/calls/met";

const onCall = () => {};
export default { name: "Lena", onCall };
export const variants = {
  callable: { name: "Lena", onCall },
  busy: { name: "Lena", disabled: true, onCall },
  // Not met yet: a chat through your profile link, or one they opened through theirs.
  notMetLink: { name: "Ari", lockedReason: callLockedReason({ met: false, link: "received" }), onCall },
  notMet: { name: "Ari", lockedReason: callLockedReason({ met: false }), onCall },
};
