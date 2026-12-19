/** Who sees which events the account is going to or interested in (default: people met). */
import { backend } from "./backend";
import { demo, saveDemo } from "./demo";
import { DEFAULT_EVENT_AUDIENCE, type EventAudience } from "./event-people";

export async function loadEventAudience(): Promise<EventAudience> {
  const api = backend().events?.audience;
  return api ? api.get() : demo.eventAudience ?? DEFAULT_EVENT_AUDIENCE;
}

export async function saveEventAudience(audience: EventAudience): Promise<EventAudience> {
  const api = backend().events?.audience;
  if (api) return api.set(audience);
  demo.eventAudience = audience;
  saveDemo();
  return audience;
}
