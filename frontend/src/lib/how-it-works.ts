import { goto } from "./router";

/** "How it works" (boards PhHow, PadHow, MacHow): a layer over the start page, opened by `?how=1`. */
const PARAM = "how";
export const howItWorksOpen = (url: URL) => url.searchParams.get(PARAM) === "1";
export function howItWorksHref(from: string = location.href) {
  const url = new URL(from, location.href);
  url.searchParams.set(PARAM, "1");
  return url.pathname + url.search + url.hash;
}
export function openHowItWorks() {
  void goto(howItWorksHref(), { reset: false, state: { howItWorks: true } });
}
/** Back to the page that opened it, or without the parameter when a link opened it. */
export function closeHowItWorks() {
  if ((history.state as { howItWorks?: boolean } | null)?.howItWorks) { history.back(); return; }
  const url = new URL(location.href);
  url.searchParams.delete(PARAM);
  void goto(url.pathname + url.search + url.hash, { replace: true, reset: false });
}
