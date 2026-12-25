import { interestLabel, isShared } from "#lib/interests";
import { t, useLanguage } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import { interestIcon } from "#lib/interest-icons";
import { LockGlyph } from "./InterestGlyphs";
import Lucide from "./Lucide";
import "./InterestChips.css";

interface Props {
  /** What the viewer may see, in order (lib/interests.ts `visibleInterests`). */
  items: { key: string; private: boolean }[];
  /** The viewer's own interests (comparison keys); compared on this device only. */
  mine: Set<string> | string[];
  /** Your own profile: private ones carry a lock, nothing is "shared". */
  own?: boolean;
}

/**
 * A profile's interests as one row of chips. Interests the viewer also has are highlighted
 * ("You both like this"); on your own profile private ones show a lock.
 */
export default function InterestChips({ items, mine: viewer, own = false }: Props) {
  useLanguage();
  if (!items.length) return null;
  const mine = viewer instanceof Set ? viewer : new Set(viewer);
  const shared = own ? 0 : items.filter(({ key }) => isShared(key, mine)).length;
  return (
    <div className="interest-chips" data-component="InterestChips">
      <ul className="interest-chip-row" aria-label={t("interests.title")} data-component="InterestChips">
        {items.map(({ key, private: hidden }) => {
          const both = !own && isShared(key, mine);
          return (
            <li key={key} className={["interest-chip", both ? "shared" : "", own && hidden ? "private" : ""].filter(Boolean).join(" ")}
              data-interest={key} data-shared={both || undefined} data-component="InterestChips">
              {own && hidden ? <LockGlyph size={REFINED ? 17 : undefined} /> : REFINED ? <Lucide name={interestIcon(key)} size={17} /> : null}
              <span>{interestLabel(key)}</span>
              {both ? <span className="sr-only">{t("interests.a11yBothLikeSuffix")}</span> : null}
              {own && hidden ? <span className="sr-only">{t("interests.a11yPrivateSuffix")}</span> : null}
            </li>
          );
        })}
      </ul>
      {shared ? (
        <p className="interest-chips-note" data-component="InterestChips">
          <span className="interest-dot" aria-hidden="true" />
          {t("interests.inCommon", { count: shared })}
        </p>
      ) : null}
    </div>
  );
}
