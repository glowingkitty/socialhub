import { installLateDetails } from "#lib/backend/test-own-details";

installLateDetails();
export default {
  onSaved: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "saved" })),
};
