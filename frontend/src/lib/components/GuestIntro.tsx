import "./GuestIntro.css";

export default function GuestIntro({ onSignup }: { onSignup: () => void }) {
  return (
    <section className="guest-intro" aria-labelledby="guest-heading">
      <h1 id="guest-heading">SocialHub</h1>
      <p>Meet friends in person &amp;<br />stay connected.<br />No ads, no bots, privacy first.</p>
      <button type="button" onClick={onSignup}>Sign up</button>
      <details>
        <summary>Or learn more</summary>
        <p>Browse public profiles and posts as a guest. Create a free account to sync your contacts and chats across devices.</p>
      </details>
    </section>
  );
}
