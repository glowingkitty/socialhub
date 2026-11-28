const fire = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = {
  onSave: (change: unknown) => { fire(`save:${JSON.stringify(change)}`); return Promise.resolve(); },
  onCancel: () => fire("cancel"),
};

/** Account Edit profile: the username is shown, the private name is editable. */
export default { username: "chris_k", usernameEditable: false, privateName: "Christopher", ...callbacks };
export const variants = {
  noPrivateName: { privateName: "" },
  guest: { username: "mika_42", usernameEditable: true, privateName: "Mika" },
  failing: { onSave: () => Promise.reject(new Error("The server can’t be reached.")) },
};
