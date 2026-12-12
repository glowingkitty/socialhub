// Previews render the form itself (the sheet is a modal around it).
export default { reason: "profile", renewal: false, initialName: "", onAccept: () => {}, onCancel: () => {}, onLogIn: () => {} };
export const variants = {
  share: { reason: "share", renewal: false, initialName: "Mika", onAccept: () => {}, onCancel: () => {} },
  renewal: { reason: "profile", renewal: true, initialName: "Mika", onAccept: () => {}, onCancel: () => {} },
};
