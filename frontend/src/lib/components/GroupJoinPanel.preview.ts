

const preview = { chatId: "11111111-2222-4333-8444-555555555555", name: "Climbing crew", photo: "", members: 12, member: false, full: false };
const base = { preview, stage: "ready" as const, error: "", needsProfile: true, onJoin: () => {}, onClose: () => {} };
export default base;
export const variants = {
  signedIn: { ...base, needsProfile: false },
  waiting: { ...base, needsProfile: false, stage: "waiting" as const },
  expired: { ...base, preview: null, stage: "error" as const, error: "This invite link has expired. Ask an admin of the group for a new one." },
  loading: { ...base, preview: null, stage: "loading" as const },
};
