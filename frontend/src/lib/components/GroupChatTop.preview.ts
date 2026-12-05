const action = (detail: string) => async () => { document.dispatchEvent(new CustomEvent("preview-action", { detail })); };
const anna = { id: "r1", personId: "acct:anna", name: "Anna", guest: true, approved: false };
const ben = { id: "r2", personId: "acct:ben", name: "Ben Ortiz", guest: false, approved: false };
const base = { members: 6, requests: [], onInvite: () => {}, onAccept: action("accept"), onDecline: action("decline") };
export default base;
export const variants = {
  requests: { ...base, requests: [anna, ben] },
  full: { ...base, members: 20, requests: [anna] },
};
