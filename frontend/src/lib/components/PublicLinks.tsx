/**
 * Someone's public ways to reach them (the links they marked "Show to everyone"), as the same
 * circles as on contacts. Shown to everyone on their public profile. Native: PublicLinksView.
 */
import { t } from "#lib/i18n";
import type { PublicLink } from "#lib/backend/types";
import PlatformIcon, { type IconPlatform } from "./PlatformIcon";
import "./PrivateMessengers.css";

const LABEL: Record<PublicLink["platform"], string> = {
  signal: "Signal", telegram: "Telegram", whatsapp: "WhatsApp", instagram: "Instagram", phone: "Phone", email: "Email", link: "Link",
};
/** Only links with a safe scheme open; anything else shows as text. */
export const safeHref = (href?: string | null) => href && /^(https?:|tel:|mailto:|sms:|sgnl:)/i.test(href) ? href : null;

export default function PublicLinks({ links }: { links: PublicLink[] }) {
  return (
    <section className="about-messengers" aria-label={t("addContact.waysToReachThem")} data-component="PrivateMessengers">
      <ul className="messenger-circles" data-component="PrivateMessengers">
        {links.map((link, index) => {
          const href = safeHref(link.href);
          const icon = (link.platform === "link" ? "link" : link.platform) as IconPlatform;
          const name = `${LABEL[link.platform]} ${link.label ?? link.raw}`;
          return (
            <li key={`${link.platform}-${index}`} data-field={link.platform} data-component="PrivateMessengers">
              {href ? (
                <a className="messenger-circle" href={href} aria-label={t("addContact.a11yOpenLink", { name })} title={link.label ?? link.raw}
                  {...(/^https?:/i.test(href) ? { target: "_blank", rel: "noopener noreferrer" } : {})} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon} />
                </a>
              ) : (
                <span className="messenger-circle" role="img" aria-label={name} data-component="PrivateMessengers"><PlatformIcon platform={icon} /></span>
              )}
              <small data-component="PrivateMessengers">{LABEL[link.platform]}</small>
            </li>
          );
        })}
      </ul>
    </section>
  );
}
