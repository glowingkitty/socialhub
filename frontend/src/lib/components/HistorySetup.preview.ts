import { demoHistory } from "../demo-history";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default { history: demoHistory, onClose: () => action("close"), pollEvery: 1500 };
