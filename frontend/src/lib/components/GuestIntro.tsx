import { LegalLinks } from "#lib/legal/LegalDocument";
import "./GuestIntro.css";

export default function GuestIntro({ onSignup, hasGuestData = false }: { onSignup: () => void; hasGuestData?: boolean }) {
  return (
    <section className="guest-intro" aria-labelledby="guest-heading">
      <h1 id="guest-heading">SocialHub</h1>
      <p>Meet friends in person &amp;<br />stay connected.<br />No ads, no bots, privacy first.</p>
      <button type="button" onClick={onSignup}>{hasGuestData ? "Sign up to sync" : "Sign up"}</button>
      {hasGuestData ? <p className="guest-sync-note">Your data is saved in this browser. Clearing site data removes your guest contacts and access to your chats. Sign up to sync across devices.</p> : null}
      <details>
        <summary>Or learn more</summary>
        <p>Browse public profiles and posts as a guest. Create a free account to sync your contacts and chats across devices.</p>
      </details>
      <LegalLinks className="guest-legal" />
    </section>
  );
}
