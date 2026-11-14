import { useReducer, useRef } from "react";

/** Mutable local cells preserve synchronous updates across a single interaction. */
export function useLocalValue<T>(initial: T): { current: T };
export function useLocalValue<T>(initial: undefined): {
  current: T | undefined;
};
export function useLocalValue<T>(initial: T | undefined) {
  const [, render] = useReducer((version: number) => version + 1, 0);
  const value = useRef(initial);
  const cell = useRef<{ current: T | undefined } | null>(null);
  if (!cell.current)
    cell.current = {
      get current() {
        return value.current;
      },
      set current(next) {
        if (Object.is(value.current, next)) return;
        const previous = value.current;
        value.current = next;
        // DOM refs update during commit and do not represent visible local state.
        if (
          next instanceof Element ||
          previous instanceof Element ||
          (next == null && previous == null)
        )
          return;
        render();
      },
    };
  return cell.current;
}
