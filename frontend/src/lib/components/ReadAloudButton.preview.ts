const controls = { onPlay() {}, onConfirm() {}, onDismiss() {}, onCancel() {} };
export default controls;
export const variants = {
  consent: { ...controls, confirmation: true },
  progress: { ...controls, progress: { bytes: 176_400_000, speed: 4_300_000, waiting: false } },
  wifi: { ...controls, progress: { bytes: 176_400_000, speed: 0, waiting: true } },
  disabled: { ...controls, disabled: true },
  error: { ...controls, error: "download" },
  playing: { ...controls, speaking: true },
};
