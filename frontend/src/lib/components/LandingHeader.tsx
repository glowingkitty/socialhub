import { howItWorksHref, openHowItWorks } from "#lib/how-it-works";
import { t, useLanguage } from "#lib/i18n";
import GetTheApp from "./GetTheApp";
import chat from "./landing/chat.webp";
import event from "./landing/event.webp";
import person from "./landing/person.webp";
import "./LandingHeader.css";

/**
 * The start page's top for people who aren't signed in (docs/ui/refined, boards PhVisit, PadVisit,
 * MacVisit). The three pictures come from the app's previews with invented people and places
 * (scripts/landing-screens.mjs); they load after everything that matters more.
 */
export default function LandingHeader({ onSignup, onStart, hasGuestData = false }: { onSignup: () => void; /** Home: starting needs no account. */ onStart?: () => void; hasGuestData?: boolean }) {
  useLanguage();
  const screen = (src: string, place: string) =>
    <span className={`landing-phone ${place}`}><img src={src} alt="" width={450} height={974} decoding="async" fetchPriority="low" draggable={false} /></span>;
  return (
    <section className="landing" aria-labelledby="landing-title" data-component="LandingHeader">
      <div className="landing-top">
        <h1 id="landing-title" className="landing-brand">{"SocialHub" /* i18n-ignore: product name */}</h1>
        <div className="landing-main">
          <div className="landing-screens" role="img" aria-label={t("onboarding.landingScreens")}>
            {screen(event, "left")}{screen(chat, "right")}{screen(person, "middle")}
          </div>
          <div className="landing-words">
            <h2>{t("onboarding.landingTitle")}</h2>
            <p>{t("onboarding.landingNote")}</p>
            <div className="landing-actions">
              {onStart ? <button type="button" onClick={onStart}>{t("home.startNow")}</button>
                : <button type="button" onClick={onSignup}>{t(hasGuestData ? "onboarding.signUpToSync" : "onboarding.signUp")}</button>}
              <a href={howItWorksHref()} onClick={(click) => { click.preventDefault(); openHowItWorks(); }}>{t("onboarding.landingHow")}</a>
            </div>
          </div>
        </div>
      </div>
      {/* The guest's data lives only in this browser (Marco, 30 Nov 2026). */}
      {hasGuestData ? <aside className="landing-note" aria-label={t("onboarding.a11yGuestData")}>{t("onboarding.guestDataNote")}</aside> : null}
      <GetTheApp />
    </section>
  );
}
