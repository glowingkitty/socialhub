const schedules = {
  items: [{
    id: "coffee-plan",
    chat_id: "lena",
    due_at: "2027-01-03T10:00:00Z",
    revision: 1,
    status: "scheduled" as const,
    body: { text: "Coffee at ten? I’ll meet you by the station." },
  }],
  save: async () => {},
  cancel: async () => {},
};

export default {
  schedules,
  canCompose: true,
  compose: false,
  onCompose: async () => {},
  onClose: () => {},
};

export const variants = {
  date: { compose: true },
  post: { kind: "post", compose: true },
  empty: { schedules: { ...schedules, items: [] } },
};
