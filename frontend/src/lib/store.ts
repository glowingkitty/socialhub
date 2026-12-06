import { useSyncExternalStore } from "react";

// Browser-local demo fixtures and presentation preferences only. Production
// domain operations will be supplied by the shared Rust client core via WASM.
let revision = 0;
let scheduled = false;
const listeners = new Set<() => void>();
const proxies = new WeakMap<object, object>();
export function changed() {
  revision++;
  if (scheduled) return;
  scheduled = true;
  queueMicrotask(() => {
    scheduled = false;
    for (const listener of listeners) listener();
  });
}
export function observable<T extends object>(value: T): T {
  if (!value || typeof value !== "object") return value;
  const prototype = Object.getPrototypeOf(value);
  if (prototype !== Object.prototype && prototype !== Array.prototype)
    return value;
  const existing = proxies.get(value);
  if (existing) return existing as T;
  const proxy = new Proxy(value, {
    get(target, key, receiver) {
      const result = Reflect.get(target, key, receiver);
      return result && typeof result === "object" ? observable(result) : result;
    },
    set(target, key, next, receiver) {
      const previous = Reflect.get(target, key, receiver);
      const ok = Reflect.set(target, key, next, receiver);
      if (ok && !Object.is(previous, next)) changed();
      return ok;
    },
    deleteProperty(target, key) {
      const existed = Reflect.has(target, key);
      const ok = Reflect.deleteProperty(target, key);
      if (ok && existed) changed();
      return ok;
    },
  });
  proxies.set(value, proxy);
  proxies.set(proxy, proxy);
  return proxy;
}
/** Called (batched, after a microtask) whenever any observable changed. */
export function subscribeStore(callback: () => void) {
  return subscribe(callback);
}
function subscribe(callback: () => void) {
  listeners.add(callback);
  return () => {
    listeners.delete(callback);
  };
}
export function useStore() {
  return useSyncExternalStore(
    subscribe,
    () => revision,
    () => 0,
  );
}
