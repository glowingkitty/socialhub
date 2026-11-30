/**
 * Leaflet's keyboard handler focuses the map on mouse down and then "restores" the page scroll from
 * body/documentElement.scrollTop, which can read 0 and throw a scrolled list back to its top (owner
 * report, 30 Nov 2026: tapping a place far down the Events list). Focus without scrolling instead.
 * Every map component imports this module before it creates its map.
 */
import L from "leaflet";

type KeyboardHandler = { _focused?: boolean; _map: L.Map };
const keyboard = (L.Map as unknown as { Keyboard?: { prototype: { _onMouseDown: (this: KeyboardHandler) => void } } }).Keyboard;
if (keyboard) {
  keyboard.prototype._onMouseDown = function (this: KeyboardHandler) {
    if (this._focused) return;
    this._map.getContainer().focus({ preventScroll: true });
  };
}
