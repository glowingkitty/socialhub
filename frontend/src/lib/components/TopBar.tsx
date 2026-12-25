import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import Lucide from "./Lucide";
import PersonIcon from "./PersonIcon";
import RoundButton from "./RoundButton";
import "./TopBar.css";

interface Props {
  /** "…" on the five sections; an opened item has no menu (docs/ui/refined/README.md). */
  onMenu?: () => void;
  menuOpen?: boolean;
  /** An opened item: back, with the name of the section it goes to. */
  back?: { label: string; onBack: () => void };
  onShare?: () => void;
  shareOpen?: boolean;
  onProfile?: () => void;
  /** Your own profile is open: Share stands alone. */
  ownProfile?: boolean;
  avatar?: string;
  hidden?: boolean;
  inert?: boolean;
  children?: ReactNode;
}

/** The refined design's top bar: "…" or back on the left, Share joined to your own picture on the right. */
export default function TopBar({ onMenu, menuOpen, back, onShare, shareOpen, onProfile, ownProfile, avatar, hidden, inert, children }: Props) {
  return <header className="sc-appshell app-header top-bar" aria-hidden={hidden || undefined} inert={inert || undefined} data-component="TopBar">
    {back ? <BackPill {...back} />
      : onMenu ? <RoundButton icon="ellipsis" label={t("a11y.openMenu")} size={48} iconSize={26} stroke={3} aria-expanded={!!menuOpen} className="sc-appshell more-toggle" onClick={onMenu} />
      : <span />}
    {children}
    <div className="sc-appshell header-right" data-own-profile={ownProfile || undefined}>
      {onShare ? <button type="button" className="sc-appshell utility share" aria-label={t("a11y.shareProfile")} title={t("a11y.shareProfile")}
        aria-expanded={!!shareOpen} aria-controls="context-pane" onClick={onShare}>
        <Lucide name="share-2" size={21} stroke={2.2} />
        <span className="sc-appshell share-label" aria-hidden="true">{t("common.share")}</span>
      </button> : null}
      {onProfile ? <button type="button" className={["sc-appshell", "my-profile", avatar ? "" : "no-photo"].filter(Boolean).join(" ")} aria-label={t("a11y.ownProfile")}
        aria-expanded={!!ownProfile} aria-hidden={ownProfile || undefined} tabIndex={ownProfile ? -1 : undefined} onClick={onProfile}>
        {avatar ? <img src={avatar} alt="" className="sc-appshell" /> : <span className="sc-appshell profile-icon" data-testid="profile-person-icon"><PersonIcon /></span>}
      </button> : null}
    </div>
  </header>;
}

/** "‹ People": back from an opened item, named after where it goes. */
export function BackPill({ label, onBack }: { label: string; onBack: () => void }) {
  return <button type="button" className="back-pill" aria-label={t("a11y.backTo", { label })} onClick={onBack} data-component="TopBar">
    <Lucide name="chevron-left" size={22} stroke={2.6} />{label}
  </button>;
}
