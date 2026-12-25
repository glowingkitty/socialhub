import { installLateDetails } from "#lib/backend/test-own-details";

installLateDetails();
export default {
  field: "interests",
  onClose: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close-people-setup" })),
};
export const variants = {
  age: { field: "birthYear" },
  gender: { field: "gender" },
  languages: { field: "languages" },
  distance: { field: "city" },
};
