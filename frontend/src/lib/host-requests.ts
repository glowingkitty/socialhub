import { observable } from "./store";

/** The event whose join requests the host is looking at (components/HostRequests.tsx). */
export const hostRequests = observable({ event: null as string | null });
export const showRequests = (event: string | null) => { hostRequests.event = event; };

const ID = /^[\w-]{1,64}$/;
/** A notification opened the app (`/events?requests=<id>`) or reached an open page (static/reminder-sw.js). */
export function listenForRequests(): () => void {
  const url = new URL(location.href);
  const asked = url.searchParams.get("requests");
  if (asked !== null) {
    url.searchParams.delete("requests");
    history.replaceState(history.state, "", url);
    if (ID.test(asked)) showRequests(asked);
  }
  const heard = ({ data }: MessageEvent) => {
    if (data?.type === "socialhub-open-requests" && typeof data.event === "string" && ID.test(data.event)) showRequests(data.event);
  };
  navigator.serviceWorker?.addEventListener("message", heard);
  return () => navigator.serviceWorker?.removeEventListener("message", heard);
}
