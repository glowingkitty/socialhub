import type { ContactDiscoveryConsentProps } from "./ContactDiscoveryConsent";

const consent: ContactDiscoveryConsentProps = { initialEnabled: false, onChange() {} };
export default consent;
export const variants = {
  enabled: { ...consent, initialEnabled: true },
  failed: { ...consent, onChange: async () => { throw new Error("offline"); } },
};
