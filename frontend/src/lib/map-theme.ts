/**
 * Dark map style: every OpenStreetMap map (Leaflet maps and the small tile previews)
 * follows the page background. When the effective page colour is dark (dark theme, or a
 * palette/layout with a dark background such as the compact watch layout) the root gets
 * `data-map-theme="dark"` and the tiles are restyled in CSS (see themes.css). It switches
 * live with the theme, palette and layout. No second tile server is involved, so the
 * dark style reveals nothing extra about the viewed area.
 */

function channels(color: string) {
  const match = color.match(/rgba?\(([^)]+)\)/);
  if (!match) return null;
  const [r, g, b, a = "1"] = match[1].split(/[\s,/]+/).filter(Boolean);
  return { r: Number(r), g: Number(g), b: Number(b), a: Number(a) };
}

/** Relative luminance (sRGB), 0 = black, 1 = white. */
export function luminance(color: string) {
  const parts = channels(color);
  if (!parts) return null;
  const linear = (value: number) => {
    const channel = value / 255;
    return channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * linear(parts.r) + 0.7152 * linear(parts.g) + 0.0722 * linear(parts.b);
}

function pageColor() {
  for (const element of [document.body, document.documentElement]) {
    if (!element) continue;
    const color = getComputedStyle(element).backgroundColor;
    const parts = channels(color);
    if (parts && parts.a > 0) return color;
  }
  return "rgb(255, 255, 255)";
}

function update() {
  const value = (luminance(pageColor()) ?? 1) < 0.2 ? "dark" : "light";
  if (document.documentElement.dataset.mapTheme !== value) document.documentElement.dataset.mapTheme = value;
}

let installed = false;
/** Idempotent: installed by the first map on screen and kept for the page lifetime. */
export function watchMapTheme() {
  if (installed || typeof window === "undefined") return;
  installed = true;
  let frame = 0;
  const schedule = () => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(update);
  };
  update();
  const attributes = ["data-theme", "data-palette", "style", "class"];
  new MutationObserver(schedule).observe(document.documentElement, { attributes: true, attributeFilter: attributes });
  if (document.body) new MutationObserver(schedule).observe(document.body, { attributes: true, attributeFilter: attributes });
  window.addEventListener("resize", schedule, { passive: true });
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", schedule);
}
