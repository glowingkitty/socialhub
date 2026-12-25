import { t, useLanguage } from "#lib/i18n";
import { learnMoreHref, openLearnMore } from "#lib/learn-more";
import "./GuestIntro.css";

export default function GuestIntro({ onSignup, hasGuestData = false }: { onSignup: () => void; hasGuestData?: boolean }) {
  useLanguage();
  const tagline = t("onboarding.guestTagline").split("\n");
  return (
    <section className="guest-intro" aria-labelledby="guest-heading">
      <h1 id="guest-heading">{"SocialHub" /* i18n-ignore: product name */}</h1>
      <p>{tagline.map((line, i) => (i ? [<br key={i} />, line] : line))}</p>
      <button type="button" onClick={onSignup}>{hasGuestData ? t("onboarding.signUpToSync") : t("onboarding.signUp")}</button>
      {hasGuestData ? (
        // Its own card (owner request 30 Nov 2026): the guest's data lives only in this browser.
        <aside className="guest-sync-note" aria-label={t("onboarding.a11yGuestData")}>
          <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" focusable="false">
            <path d="M4 5.5h16v10H4zM2.5 18.5h19M12 8.5v3.5M12 14.2h.01" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
          <p>{t("onboarding.guestDataNote")}</p>
        </aside>
      ) : null}
      {/* The explainer page (docs/specs/learn-more.md): what it's for and who can read what. */}
      <a className="guest-learn-more" href={learnMoreHref()} onClick={(event) => { event.preventDefault(); openLearnMore(); }}>{t("onboarding.learnMore")}</a>
      {/* Imprint, Terms, Privacy and Guidelines live in Settings → Legal (one or two taps from every
          screen); the consent sheet links Terms and Privacy. */}
    </section>
  );
}
