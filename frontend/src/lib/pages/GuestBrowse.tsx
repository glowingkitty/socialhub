import { useEffect, useState } from "react";
import { API_URL } from "#lib/backend/mode";
import GuestIntro from "#lib/components/GuestIntro";
import Modal from "#lib/Modal";
import { placeholderAvatar } from "#lib/contact-cards";
import { ui } from "#lib/demo";
import { useStore } from "#lib/store";
import type { Section } from "#lib/types";
import "./GuestBrowse.css";

type PublicProfile = { id: string; username: string; name: string; city: string | null };
type PublicPost = { id: string; username: string; text: string; created_at: string };
type Preview = { people: PublicProfile[]; posts: PublicPost[] };

export default function GuestBrowse({ section, onSignup }: { section: Section; onSignup: () => void }) {
  useStore();
  const [preview, setPreview] = useState<Preview | null>(null);
  const [error, setError] = useState(false);
  const [selected, setSelected] = useState<PublicProfile | null>(null);
  const showPeople = section === "people";
  const showPosts = section === "posts";

  useEffect(() => {
    if (!showPeople && !showPosts) return;
    const controller = new AbortController();
    fetch(`${API_URL}/public/preview`, { signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error("preview_unavailable");
        setPreview(await response.json() as Preview);
      })
      .catch(() => { if (!controller.signal.aborted) setError(true); });
    return () => controller.abort();
  }, [showPeople, showPosts]);

  const query = ui.search.trim().toLocaleLowerCase();
  const people = preview?.people.filter(({ name, username, city }) =>
    [name, username, city].some((value) => value?.toLocaleLowerCase().includes(query))) ?? [];
  const posts = preview?.posts.filter(({ username, text }) =>
    [username, text].some((value) => value.toLocaleLowerCase().includes(query))) ?? [];
  const city = people[0]?.city;
  const oneCity = city && people.every((person) => person.city === city);

  if (!showPeople && !showPosts) {
    const name = { events: "Events", spaces: "Spaces", chats: "Chats", add_contact: "Contacts", profile: "Profile" }[section];
    return <section className="guest-results guest-other"><h1>{name}</h1><p>{name} aren’t available in the guest preview yet.</p></section>;
  }

  return (
    <>
      {showPeople ? <GuestIntro onSignup={onSignup} /> : null}
      <section className={`guest-results ${showPosts ? "guest-other" : ""}`} aria-label={showPeople ? "Public profiles" : "Public posts"}>
        <h2>{showPeople ? oneCity ? <>Currently in<br />{city}</> : "Public profiles" : "Recent public posts"}</h2>
        {error ? <p role="status">Couldn’t load the public preview. Try reloading.</p>
          : !preview ? <p role="status">Loading {showPeople ? "public profiles" : "public posts"}…</p>
          : showPeople ? people.length ? (
            <div className="guest-profile-grid">
              {people.map((person) => (
                <button type="button" key={person.id} onClick={() => setSelected(person)} aria-label={`View ${person.name}’s public profile`}>
                  <img src={placeholderAvatar(person.name)} alt="" />
                  <strong>{person.name}</strong>
                </button>
              ))}
            </div>
          ) : <p>{query ? "No public profiles match your search." : "No public profiles are available yet."}</p>
            : posts.length ? (
              <div className="guest-posts">{posts.map((post) => (
                <article key={post.id}><h3>{post.username}</h3><p>{post.text}</p></article>
              ))}</div>
            ) : <p>{query ? "No public posts match your search." : "No public posts are available yet."}</p>}
      </section>
      {selected ? (
        <Modal className="guest-profile" aria-labelledby="public-profile-name" onClose={() => setSelected(null)}>
          <button type="button" onClick={() => setSelected(null)}>Close</button>
          <img src={placeholderAvatar(selected.name)} alt="" />
          <h2 id="public-profile-name">{selected.name}</h2>
          <p>@{selected.username}</p>
          {selected.city ? <p>{selected.city}</p> : null}
        </Modal>
      ) : null}
    </>
  );
}
