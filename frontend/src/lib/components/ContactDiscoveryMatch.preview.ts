import type { ContactDiscoveryMatchProps } from "./ContactDiscoveryMatch";

const match: ContactDiscoveryMatchProps = { name: "Anna", onConnect: async () => {} };
export default match;
export const variants = {
  failed: { ...match, onConnect: async () => { throw new Error("offline"); } },
};
