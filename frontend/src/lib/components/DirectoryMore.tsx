/**
 * The end of the People directory list (lib/public-directory.ts): loads the next page as soon as
 * it scrolls near the screen, with placeholder cards of the final size so nothing jumps.
 */
import { useEffect, useRef } from "react";
import "./DirectoryMore.css";
import { t } from "#lib/i18n";

interface Props { loading: boolean; failed: boolean; empty: boolean; onMore: () => void }

export default function DirectoryMore({ loading, failed, empty, onMore }: Props) {
  const sentinel = useRef<HTMLDivElement>(null);
  const more = useRef(onMore);
  more.current = onMore;
  useEffect(() => {
    const element = sentinel.current;
    if (!element || failed || typeof IntersectionObserver !== "function") return;
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) more.current();
    }, { rootMargin: "600px 0px" });
    observer.observe(element);
    return () => observer.disconnect();
  }, [failed, loading]);
  if (failed)
    return (
      <div className="directory-more" role="status" data-component="DirectoryMore">
        <p>{empty ? t("people.directoryFailed") : t("people.directoryMoreFailed")}</p>
        <button type="button" className="button" onClick={onMore}>{t("common.retry")}</button>
      </div>
    );
  return (
    <div ref={sentinel} className="directory-more" aria-busy={loading} data-testid="directory-more" data-component="DirectoryMore">
      <span className="sr-only" role="status">{loading ? t("people.directoryLoading") : ""}</span>
      <div className="directory-more-cards" aria-hidden="true">
        {[0, 1, 2].map((index) => <span key={index} className="directory-placeholder" />)}
      </div>
    </div>
  );
}
