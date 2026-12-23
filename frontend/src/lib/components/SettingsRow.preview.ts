import { createElement } from "react";
import ActionIcon from "./ActionIcon";

const icon = (name: "storage" | "lock" | "delete" | "shield") => createElement(ActionIcon, { name, size: 22 });
const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

/** Three choices, as in the lockdown sheet's places step. */
export default {
  kind: "choice",
  label: "Places and dates you met",
  value: "keep",
  options: [
    { value: "keep", icon: icon("storage"), label: "Keep", detail: "Nothing changes" },
    { value: "blur", icon: icon("shield"), label: "City and month only", detail: "A long label that wraps onto a second line at phone width" },
    { value: "delete", icon: icon("delete"), label: "Delete", detail: "From all your devices", tone: "danger" },
  ],
  onChange: (value: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `choose:${value}` })),
};
export const variants = {
  switchRow: { kind: "switch", icon: icon("lock"), label: "Lockdown mode", detail: "Leave fewer traces", checked: false, onChange: (on: boolean) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `switch:${on}` })) },
  arrowRow: { kind: "arrow", icon: icon("shield"), label: "What lockdown can't do", onClick: fire("open") },
};
