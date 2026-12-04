/**
 * A public profile as guests and signed-out visitors see it (People directory,
 * docs/specs/message-requests.md): public picture and background, public name, username and
 * city, their public posts and public events. Messaging needs an account: the button says
 * "Sign up to send message requests". Native: GuestProfileView.swift.
 */
import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import { useGuestAccount } from "#lib/backend/guest";
import { demo } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import { openPanel, PUBLIC_PREVIEW_PROFILE_PREFIX } from "#lib/panels";
import type { Person, Post } from "#lib/types";
import PostCard from "./PostCard";

interface Props {
  person: Person;
  onBack: () => void;
  loadPosts?: (id: string) => Promise<Post[]>;
}

export default function GuestProfile({ person, onBack, loadPosts = backend().posts.authorPosts }: Props) {
  const [posts, setPosts] = useState<Post[] | null>(null);
  const [failed, setFailed] = useState(false);
  const openAccount = useGuestAccount();
  useEffect(() => {
    let active = true;
    if (!loadPosts) return;
    void loadPosts(person.id).then(
      (list) => { if (active) setPosts(list); },
      () => { if (active) setFailed(true); },
    );
    return () => { active = false; };
  }, [person.id, loadPosts]);
  const accountId = person.id.startsWith(PUBLIC_PREVIEW_PROFILE_PREFIX) ? person.id.slice(PUBLIC_PREVIEW_PROFILE_PREFIX.length) : person.id;
  // Public events they host (the guest preview loads public events).
  const events = demo.events.filter((event) => event.audience === "public" && (event.hostId === person.id || event.hostId === `acct:${accountId}`));
  const background = person.background?.header ?? person.background?.card;

  return (
    <section className="guest-profile" data-testid="guest-profile" data-component="GuestProfile">
      <button type="button" className="back" aria-label="Back to people" onClick={onBack}>‹ People</button>
      {background ? <img className="guest-profile-background" src={background} alt="" data-testid="guest-profile-background" /> : null}
      <img className="guest-profile-photo" src={avatarSrc(person)} alt="" />
      <h2>{person.name}</h2>
      <p>@{person.handle.replace(/^@/, "")}</p>
      {person.location && <p data-testid="guest-profile-city">{person.location}</p>}
      {person.messageRequests !== false ? (
        <button type="button" className="button primary" data-testid="guest-message" onClick={() => openAccount?.("signup")}>
          Sign up to send message requests
        </button>
      ) : null}
      {events.length ? (
        <section className="guest-profile-events" aria-label="Public events">
          <h3>Public events</h3>
          <ul>
            {events.map((event) => (
              <li key={event.id}><button type="button" className="text-button" onClick={() => openPanel({ kind: "event", id: event.id })}>{event.title}</button></li>
            ))}
          </ul>
        </section>
      ) : null}
      <section className="guest-profile-posts" aria-label="Public posts">
        <h3>Public posts</h3>
        {failed ? <p role="status">Public posts couldn’t load.</p>
          : posts === null ? <p role="status">Loading posts…</p>
          : posts.length === 0 ? <p>No public posts yet.</p>
          : posts.map((post) => <PostCard key={post.id} post={post} author={person} guestPublic onAuthor={() => undefined} />)}
      </section>
    </section>
  );
}
