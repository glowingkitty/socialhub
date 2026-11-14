import { useCallback, useLayoutEffect, useRef } from "react";
type Action<T extends HTMLElement, P> = (
  node: T,
  options: P,
) => { update?: (options: P) => void; destroy?: () => void } | void;
export function useAction<T extends HTMLElement, P = undefined>(
  action: Action<T, P>,
  options?: P,
) {
  const instance = useRef<ReturnType<Action<T, P>>>(undefined);
  const current = useRef(options);
  current.current = options;
  const ref = useCallback(
    (node: T | null) => {
      instance.current?.destroy?.();
      instance.current = undefined;
      if (node) instance.current = action(node, current.current as P);
    },
    [action],
  );
  useLayoutEffect(() => instance.current?.update?.(options as P), [options]);
  return ref;
}
