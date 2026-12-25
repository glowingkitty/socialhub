import { easeInOut, panelDuration, reducedMotion } from "./motion";

/**
 * The one desktop layout transition: the list beside a pane (a profile, a contact or the
 * add-contact panel) moves and resizes its cards with the pane's duration and easing.
 * FLIP: measure before, measure after, animate each card from the old box to the new one.
 */
const active = new WeakMap<HTMLElement, Animation>();
const CONTROLS = ".header-right,.nav-position,.add-fab,.filter-fab,.view-fab";
const ITEMS = ".people-heading,.posts-heading,.people-grid > [data-person-id],.gathering,.item-card,.chat-item,.post-entry";
/** Cards that keep their identity across two different lists (People ↔ add contact). */
export const PERSON_CARD = "[data-person-id]";

const desktopMotion = () => matchMedia("(min-width:900px)").matches && !reducedMotion();
const onScreen = (rect: DOMRect) =>
  rect.width && rect.height && rect.bottom > 0 && rect.top < innerHeight && rect.right > 0 && rect.left < innerWidth;

/** Animate one element from its old box to where it is now (translate, optionally scale). */
export function animateLayoutChange(node: HTMLElement, rect: DOMRect, resize: boolean, final = node.getBoundingClientRect()) {
  if (!final.width || !final.height) return undefined;
  active.get(node)?.cancel();
  const x = rect.left - final.left,
    y = rect.top - final.top;
  const sx = resize ? rect.width / final.width : 1,
    sy = resize ? rect.height / final.height : 1;
  if (Math.abs(x) < 0.5 && Math.abs(y) < 0.5 && Math.abs(sx - 1) < 0.005 && Math.abs(sy - 1) < 0.005) return undefined;
  const animation = node.animate(
    [
      { translate: `${x}px ${y}px`, scale: `${sx} ${sy}`, transformOrigin: "0 0" },
      { translate: "0px 0px", scale: "1 1", transformOrigin: "0 0" },
    ],
    { duration: panelDuration, easing: easeInOut },
  );
  active.set(node, animation);
  animation.finished.then(
    () => {
      if (active.get(node) === animation) active.delete(node);
    },
    () => {},
  );
  return animation;
}

/** Capture before the DOM updates; run the returned function after the React commit.
 * Layout changes once. Only visible, stable items animate, never the whole stage.
 */
export function captureLayoutMotion(root: HTMLElement | undefined) {
  if (!root || !desktopMotion()) return () => {};
  const snapshots: { node: HTMLElement; rect: DOMRect; resize: boolean }[] = [];
  for (const node of [...root.querySelectorAll<HTMLElement>(CONTROLS), ...root.querySelectorAll<HTMLElement>(ITEMS)]) {
    const rect = node.getBoundingClientRect();
    if (rect.top >= innerHeight && !node.matches(CONTROLS)) break;
    if (onScreen(rect)) {
      snapshots.push({ node, rect, resize: node.hasAttribute("data-person-id") });
      if (snapshots.length >= 24) break;
    }
  }
  return () => {
    for (const { node, rect, resize } of snapshots) if (node.isConnected) animateLayoutChange(node, rect, resize);
  };
}

/**
 * The same transition between two lists that show the same cards (the People grid and
 * the add-contact column): each visible card in `to` moves from where the matching card
 * (same `data-person-id`) is in `from`. Both must be laid out (call after the commit,
 * before paint). Returns the started animations.
 */
export function animateMatchingCards(from: Element, to: Element) {
  if (!desktopMotion()) return [];
  const before = new Map<string, DOMRect>();
  for (const node of from.querySelectorAll<HTMLElement>(PERSON_CARD)) {
    const rect = node.getBoundingClientRect();
    if (onScreen(rect)) before.set(node.dataset.personId!, rect);
  }
  const animations: Animation[] = [];
  for (const node of to.querySelectorAll<HTMLElement>(PERSON_CARD)) {
    const rect = before.get(node.dataset.personId!);
    const final = node.getBoundingClientRect();
    if (!rect || !onScreen(final)) continue;
    const animation = animateLayoutChange(node, rect, true, final);
    if (animation) animations.push(animation);
    if (animations.length >= 24) break;
  }
  return animations;
}

/** Ids of the person cards on screen now, in order (the People grid's order). */
export function personCardOrder(root: ParentNode = document) {
  return [...root.querySelectorAll<HTMLElement>(`.section-content ${PERSON_CARD}`)].map((node) => node.dataset.personId!);
}
