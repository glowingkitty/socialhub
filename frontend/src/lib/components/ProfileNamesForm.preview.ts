const fire = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = {
  onSave: (change: unknown) => { fire(`save:${JSON.stringify(change)}`); return Promise.resolve(); },
  onCancel: () => fire("cancel"),
};

/** Account Edit profile: the username is shown, the private name is editable. */
export default { username: "chris_k", privateName: "Christopher", ...callbacks };
export const variants = {
  noPrivateName: { privateName: "" },
  /** A guest: no username, the private name is required. */
  guest: { username: "", privateName: "Mika", nameRequired: true },
  failing: { onSave: () => Promise.reject(new Error("The server can’t be reached.")) },
};
