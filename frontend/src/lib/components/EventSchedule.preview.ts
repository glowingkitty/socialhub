import { congressEvents } from "#lib/conference-schedule";

export default {
  sessions: congressEvents.slice(1),
  onOpen: (id: string) => window.dispatchEvent(new CustomEvent("schedule-preview-select", { detail: id })),
};
