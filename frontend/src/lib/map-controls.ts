/**
 * Zoom +/- on a full map: on the left, vertically centred in the part of the map that is
 * actually usable, i.e. below the floating top bar and the top safe area, and above the
 * bottom tab bar and the bottom safe area:
 *
 *   top    = max(map top, top bar bottom, safe-area top)
 *   bottom = min(map bottom, tab bar top, viewport height − safe-area bottom)
 *   centre = (top + bottom) / 2 − map top        → `--zoom-center` on the map element
 *
 * The control corner is then moved to that point and shifted up by half its own height
 * (CSS), so the control's centre sits exactly on the usable area's centre.
 */
let safeProbe: HTMLElement | null = null;
function safeArea() {
  if (!safeProbe) {
    safeProbe = document.createElement("div");
    safeProbe.setAttribute("aria-hidden", "true");
    safeProbe.style.cssText =
      "position:fixed;visibility:hidden;pointer-events:none;top:0;left:0;padding:env(safe-area-inset-top) 0 env(safe-area-inset-bottom) 0";
    document.body.append(safeProbe);
  }
  const style = getComputedStyle(safeProbe);
  return { top: parseFloat(style.paddingTop) || 0, bottom: parseFloat(style.paddingBottom) || 0 };
}

export function usableCentre(element: HTMLElement) {
  const box = element.getBoundingClientRect();
  const safe = safeArea();
  const header = document.querySelector(".app-header")?.getBoundingClientRect();
  const nav = document.querySelector(".nav-position")?.getBoundingClientRect();
  const navShown = nav && nav.height > 0 && getComputedStyle(document.querySelector(".nav-position")!).display !== "none";
  const top = Math.max(box.top, header && header.height ? header.bottom : 0, safe.top);
  const bottom = Math.min(box.bottom, navShown ? nav!.top : innerHeight, innerHeight - safe.bottom);
  // A map squeezed out of the usable band falls back to its own middle.
  return (bottom > top ? (top + bottom) / 2 : (box.top + box.bottom) / 2) - box.top;
}

/** Keeps `--zoom-center` on `element` up to date; returns the cleanup. */
export function centreZoomControl(element: HTMLElement) {
  let frame = 0;
  const update = () => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(() => element.style.setProperty("--zoom-center", `${usableCentre(element)}px`));
  };
  element.style.setProperty("--zoom-center", `${usableCentre(element)}px`);
  const resize = new ResizeObserver(update);
  resize.observe(element);
  addEventListener("resize", update);
  addEventListener("scroll", update, { capture: true, passive: true });
  return () => {
    cancelAnimationFrame(frame);
    resize.disconnect();
    removeEventListener("resize", update);
    removeEventListener("scroll", update, { capture: true });
  };
}
