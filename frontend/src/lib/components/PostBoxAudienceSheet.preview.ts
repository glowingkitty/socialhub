import type { PostBoxAudience } from "./PostBox";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const audiences: PostBoxAudience[] = [{ value: "met", label: "Met" }, { value: "close", label: "Close friends" }, { value: "public", label: "Everyone" }];
const base = { audiences, audience: "met", onAudience: action, onClose: () => action("close") };
export default base;
export const variants = {
  paused: { ...base, audiences: audiences.map((item) => item.value === "public" ? { ...item, paused: true } : item), note: "Public posting is paused until 2 January." },
};
