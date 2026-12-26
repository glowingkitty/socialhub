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
  /** Your own profile is open; the bar stays as it is (docs/ui/refined, `MyProj`). */
  ownProfile?: boolean;
  avatar?: string;
  hidden?: boolean;
  inert?: boolean;
  /** Over the start page's brown header (LandingHeader). */
  landing?: boolean;
  /** Someone new here: "Log in" stands where your picture is. Share stays: it connects people without an account. */
  onLogIn?: () => void;
  children?: ReactNode;
}

/** The refined design's top bar: "…" or back on the left, Share joined to your own picture on the right. */
export default function TopBar({ onMenu, menuOpen, back, onShare, shareOpen, onProfile, ownProfile, avatar, hidden, inert, landing, onLogIn, children }: Props) {
  return <header className={`sc-appshell app-header top-bar${landing ? " on-landing" : ""}`} aria-hidden={hidden || undefined} inert={inert || undefined} data-component="TopBar">
    {back ? <BackPill {...back} />
      : onMenu ? <RoundButton icon="ellipsis" label={t("a11y.openMenu")} size={48} iconSize={26} stroke={3} aria-expanded={!!menuOpen} className="sc-appshell more-toggle" onClick={onMenu} />
      : <span />}
    {children}
    <div className="sc-appshell header-right">
      {onShare ? <button type="button" className="sc-appshell utility share" aria-label={t("a11y.shareProfile")} title={t("a11y.shareProfile")}
        aria-expanded={!!shareOpen} aria-controls="context-pane" onClick={onShare}>
        <Lucide name="share-2" size={21} stroke={2.2} />
      </button> : null}
      {onLogIn ? <button type="button" className="top-log-in" onClick={onLogIn}>{t("onboarding.logIn")}</button> : onProfile ? <button type="button" className={["sc-appshell", "my-profile", avatar ? "" : "no-photo"].filter(Boolean).join(" ")} aria-label={t("a11y.ownProfile")}
        aria-expanded={!!ownProfile} onClick={onProfile}>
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
