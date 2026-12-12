/**
 * Still copies of the detail page another one was opened over (lib/edge-swipe.ts), by the
 * history depth (`appDepth`, lib/panels.ts) of the page opened on top: a swipe back from a chat
 * opened on a profile shows that profile behind it. Taken when the new page is opened, before
 * it renders (the pane element is often reused for the next page).
 */
const snapshots = new Map<number, { node: HTMLElement; scrollTop: number }>();

export function rememberPaneBehind(depth: number) {
  const pane = typeof document === "undefined" ? null : document.getElementById("context-pane");
  for (const key of [...snapshots.keys()]) if (key >= depth) snapshots.delete(key);
  if (!pane) return;
  const node = pane.cloneNode(true) as HTMLElement;
  for (const element of [node, ...node.querySelectorAll<HTMLElement>("[id]")]) element.removeAttribute("id");
  // A still picture: no second player that could load or play anything.
  for (const audio of node.querySelectorAll("audio")) audio.remove();
  for (const video of node.querySelectorAll("video")) {
    video.removeAttribute("autoplay");
    video.removeAttribute("src");
    video.preload = "none";
    for (const source of video.querySelectorAll("source")) source.remove();
  }
  snapshots.set(depth, { node, scrollTop: pane.scrollTop });
}

export const paneBehind = (depth: number) => snapshots.get(depth);
