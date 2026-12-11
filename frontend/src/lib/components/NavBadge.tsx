import { useStore } from "#lib/store";
import { social } from "#lib/social";
import { t } from "#lib/i18n";
import "./NavBadge.css";

/** Count of open connection requests on the People tab (nothing when there are none). */
export function peopleBadgeCount() {
  return social.incoming.length;
}
export default function NavBadge({ section }: { section: string }) {
  useStore();
  const count = section === "people" ? peopleBadgeCount() : 0;
  if (!count) return null;
  return (
    <span className="nav-badge" data-testid={`${section}-badge`} data-component="NavBadge">
      <span aria-hidden="true">{count > 9 ? "9+" : count}</span>
      <span className="sr-only">, {t("a11y.connectionRequestsBadge", { count })}</span>
    </span>
  );
}
