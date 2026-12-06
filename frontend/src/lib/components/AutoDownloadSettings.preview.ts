const onChange = (type: string, network: string, on: boolean) =>
  document.dispatchEvent(new CustomEvent("preview-action", { detail: { type, network, on } }));
const defaults = {
  voice: { wifi: true, cellular: true },
  photo: { wifi: true, cellular: true },
  video: { wifi: true, cellular: false },
  file: { wifi: true, cellular: false },
};
export default { settings: defaults, onChange };
export const variants = {
  allOff: { settings: { voice: { wifi: false, cellular: false }, photo: { wifi: false, cellular: false }, video: { wifi: false, cellular: false }, file: { wifi: false, cellular: false } }, onChange },
};
