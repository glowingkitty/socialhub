

const preview = { chatId: "11111111-2222-4333-8444-555555555555", name: "Climbing crew", photo: "", members: 12, member: false, full: false, approval: true, capacity: 20 };
const base = { preview, stage: "ready" as const, error: "", needsProfile: true, onJoin: () => {}, onClose: () => {} };
export default base;
export const variants = {
  signedIn: { ...base, needsProfile: false },
  waiting: { ...base, needsProfile: false, stage: "waiting" as const, waiting: "approval" as const },
  waitingRoom: { ...base, needsProfile: false, stage: "waiting" as const, waiting: "room" as const },
  full: { ...base, needsProfile: false, preview: { ...preview, members: 20, full: true } },
  expired: { ...base, preview: null, stage: "error" as const, error: "This invite link has expired. Ask an admin of the group for a new one." },
  loading: { ...base, preview: null, stage: "loading" as const },
};
