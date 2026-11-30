import "./GuestIntro.css";

export default function GuestIntro({ onSignup, hasGuestData = false }: { onSignup: () => void; hasGuestData?: boolean }) {
  return (
    <section className="guest-intro" aria-labelledby="guest-heading">
      <h1 id="guest-heading">SocialHub</h1>
      <p>Meet friends in person &amp;<br />stay connected.<br />No ads, no bots, privacy first.</p>
      <button type="button" onClick={onSignup}>{hasGuestData ? "Sign up to sync" : "Sign up"}</button>
      {hasGuestData ? (
        // Its own card (owner request 30 Nov 2026): the guest's data lives only in this browser.
        <aside className="guest-sync-note" aria-label="Guest data">
          <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" focusable="false">
            <path d="M4 5.5h16v10H4zM2.5 18.5h19M12 8.5v3.5M12 14.2h.01" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
          <p>Saved only in this browser: clearing site data removes your guest contacts and chats. Sign up to sync across devices.</p>
        </aside>
      ) : null}
      <details>
        <summary>Or learn more</summary>
        <p>Browse public profiles and posts as a guest. Create a free account to sync your contacts and chats across devices.</p>
      </details>
      {/* Imprint, Terms, Privacy and Guidelines live in Settings → Legal (one or two taps from every
          screen); the consent sheet links Terms and Privacy. */}
    </section>
  );
}
