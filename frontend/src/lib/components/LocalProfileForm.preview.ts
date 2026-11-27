// Previews render the form itself (the sheet is a modal around it).
export default { reason: "profile", renewal: false, initialName: "", onAccept: () => {}, onCancel: () => {} };
export const variants = {
  share: { reason: "share", renewal: false, initialName: "mika_42", onAccept: () => {}, onCancel: () => {} },
  renewal: { reason: "profile", renewal: true, initialName: "mika_42", onAccept: () => {}, onCancel: () => {} },
};
