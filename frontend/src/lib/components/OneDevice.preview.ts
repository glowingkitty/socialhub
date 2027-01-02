import ended from "./PlusEndedSheet.preview";

/** Somebody who never had Plus and uses two devices. */
export default { ...ended, devices: ended.devices.slice(0, 2), hadPlus: false };
