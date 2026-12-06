const noop = () => {};
export default { seconds: 0, canChange: true, onChoose: noop, onClose: noop };
export const variants = {
  hour: { seconds: 3600, canChange: true, onChoose: noop, onClose: noop },
  /** Group members who aren't admins: read-only. */
  readOnly: { seconds: 604800, canChange: false, onChoose: noop, onClose: noop },
};
