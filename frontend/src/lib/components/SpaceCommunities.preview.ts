const api = {
  create: async () => ({ id: 'makers', channelId: 'general' }),
  atSpace: async () => [{ id: 'repair-club', title: 'Repair Club', description: 'Fixing things together every second Tuesday.', approved: true }],
  manageSpace: async () => { throw new Error('not managing'); },
  approveLink: async () => {}, removeLink: async () => {},
};
const space = { id: 'xhain', title: 'xHain Hack & Makespace', x: 0, y: 0 };
export default { space, spaces: [space], api, onCreated: () => {} };
export const variants = { empty: { space, spaces: [space], api: { ...api, atSpace: async () => [] }, onCreated: () => {} } };
