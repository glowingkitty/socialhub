import { useCallback, useEffect, useState } from "react";

/** Start decoding a transcript attachment when it approaches the scrollport; keep it ready until unmount. */
export function useChatMediaVisibility() {
  const [node, setNode] = useState<HTMLElement | null>(null);
  const [ready, setReady] = useState(false);
  const ref = useCallback((element: HTMLElement | null) => setNode(element), []);
  useEffect(() => {
    if (!node || ready) return;
    const root = node.closest('[role="log"]');
    if (!root || typeof IntersectionObserver === "undefined") { setReady(true); return; }
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) { setReady(true); observer.disconnect(); }
    }, { root, rootMargin: "200px 0px" });
    observer.observe(node);
    return () => observer.disconnect();
  }, [node, ready]);
  return { ref, ready };
}
