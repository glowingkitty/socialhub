/** A short tap on devices that can vibrate (the browser counterpart of the Apple app's haptics). */
export function tick() {
  if (typeof navigator !== "undefined" && typeof navigator.vibrate === "function") {
    try { navigator.vibrate(12); } catch { /* not allowed here */ }
  }
}
