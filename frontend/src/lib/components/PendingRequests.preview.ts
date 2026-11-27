const requests = [
  { id: "r1", personId: "acct:a1", name: "river_jo", avatar: "" },
  { id: "r2", personId: "acct:a2", name: "mika_42", avatar: "" },
  { id: "r3", personId: "acct:a3", name: "sam", avatar: "" },
];
const accept = () => Promise.resolve();
export default { requests, onAccept: accept, onDecline: accept };
export const variants = {
  one: { requests: requests.slice(0, 1), onAccept: accept, onDecline: accept },
  open: { requests, onAccept: accept, onDecline: accept, initiallyOpen: true },
};
