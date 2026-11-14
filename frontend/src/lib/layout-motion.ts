import { panelDuration, reducedMotion } from "./motion";

const active = new WeakMap<HTMLElement, Animation>();
/** Capture before the DOM updates; run the returned function after the React commit.
 * Layout changes once. Only visible, stable items animate, never the whole stage.
 */
export function captureLayoutMotion(root: HTMLElement | undefined) {
  if (!root || !matchMedia("(min-width:900px)").matches || reducedMotion())
    return () => {};
  const snapshots: { node: HTMLElement; rect: DOMRect; resize: boolean }[] = [];
  const controls = root.querySelectorAll<HTMLElement>(
    ".header-right,.nav-position,.add-fab,.filter-fab",
  );
  const items = root.querySelectorAll<HTMLElement>(
    ".people-heading,.posts-heading,.people-grid > [data-person-id],.gathering,.chat-item,.post-entry",
  );
  for (const node of [...controls, ...items]) {
    const rect = node.getBoundingClientRect();
    if (
      rect.top >= innerHeight &&
      !node.matches(".header-right,.nav-position,.add-fab,.filter-fab")
    )
      break;
    if (
      rect.width &&
      rect.height &&
      rect.bottom > 0 &&
      rect.top < innerHeight &&
      rect.right > 0 &&
      rect.left < innerWidth
    ) {
      snapshots.push({
        node,
        rect,
        resize: node.hasAttribute("data-person-id"),
      });
      if (snapshots.length >= 24) break;
    }
  }
  return () => {
    // Finish all writes/cancellations before the single batch of final reads.
    for (const { node } of snapshots) active.get(node)?.cancel();
    const changes = snapshots
      .filter(({ node }) => node.isConnected)
      .map((snapshot) => ({
        ...snapshot,
        final: snapshot.node.getBoundingClientRect(),
      }));
    for (const { node, rect, final, resize } of changes) {
      if (!final.width || !final.height) continue;
      const x = rect.left - final.left,
        y = rect.top - final.top;
      const sx = resize ? rect.width / final.width : 1,
        sy = resize ? rect.height / final.height : 1;
      if (
        Math.abs(x) < 0.5 &&
        Math.abs(y) < 0.5 &&
        Math.abs(sx - 1) < 0.005 &&
        Math.abs(sy - 1) < 0.005
      )
        continue;
      const animation = node.animate(
        [
          {
            translate: `${x}px ${y}px`,
            scale: `${sx} ${sy}`,
            transformOrigin: "0 0",
          },
          { translate: "0px 0px", scale: "1 1", transformOrigin: "0 0" },
        ],
        { duration: panelDuration, easing: "cubic-bezier(.215,.61,.355,1)" },
      );
      active.set(node, animation);
      animation.finished.then(
        () => {
          if (active.get(node) === animation) active.delete(node);
        },
        () => {},
      );
    }
  };
}
