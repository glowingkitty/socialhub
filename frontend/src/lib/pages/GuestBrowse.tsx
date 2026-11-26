import { useEffect, useState } from "react";
import { API_URL } from "#lib/backend/mode";
import GuestIntro from "#lib/components/GuestIntro";
import Modal from "#lib/Modal";
import { placeholderAvatar } from "#lib/contact-cards";
import { demo, ui } from "#lib/demo";
import { events as sampleEvents, people as samplePeople, posts as samplePosts, spaces as sampleSpaces } from "#lib/fixtures";
import { openPanel } from "#lib/panels";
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
  const [selected, setSelected] = useState<(PublicProfile & { dummy: boolean }) | null>(null);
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

  if (section === "events" || section === "spaces") {
    const items = section === "events" ? sampleEvents : sampleSpaces;
    return <section className="guest-results guest-other">
      <h1>{section === "events" ? "Events" : "Spaces"}</h1>
      <h2>Dummy data</h2>
      <div className="guest-posts">{items.filter((item) => item.title.toLocaleLowerCase().includes(query)).map((item) => (
        <article key={item.id}><h3>{item.title}</h3><p>{item.description}</p></article>
      ))}</div>
    </section>;
  }

  if (!showPeople && !showPosts) {
    const name = { chats: "Chats", add_contact: "Contacts", profile: "Profile" }[section];
    return <section className="guest-results guest-other"><h1>{name}</h1><p>{name} aren’t available in the guest preview yet.</p></section>;
  }

  const sampleProfiles = samplePeople.map((person) => ({
    id: person.id, username: person.handle.replace(/^@/, ""), name: person.name, city: person.location,
  })).filter(({ name, username, city }) => [name, username, city].some((value) => value.toLocaleLowerCase().includes(query)));
  const profileGrid = (profiles: PublicProfile[], dummy = false) => (
    <div className="guest-profile-grid">
      {profiles.map((person) => (
        <button type="button" key={person.id} onClick={() => setSelected({ ...person, dummy })} aria-label={`View ${person.name}’s ${dummy ? "dummy" : "public"} profile`}>
          <img src={placeholderAvatar(person.name)} alt="" />
          <strong>{person.name}</strong>
        </button>
      ))}
    </div>
  );

  return (
    <>
      {showPeople ? <GuestIntro onSignup={onSignup} hasGuestData={!!(demo.contacts.length || demo.conversations.length)} /> : null}
      {showPeople && demo.contacts.length ? <section className="guest-results guest-contacts" aria-label="Your contacts">
        <h2>Your contacts</h2>
        <ul>{demo.contacts.filter(({ name }) => name.toLocaleLowerCase().includes(query)).map((contact) => (
          <li key={contact.id}><button type="button" className="button outline" onClick={() => openPanel({ kind: "contact", id: contact.id })}>{contact.name}</button></li>
        ))}</ul>
      </section> : null}
      <section className={`guest-results ${showPosts ? "guest-other" : ""}`} aria-label={showPeople ? "Public profiles" : "Public posts"}>
        <h2>{showPeople ? oneCity ? <>Currently in<br />{city}</> : "Public profiles" : "Recent public posts"}</h2>
        {error ? <p role="status">Couldn’t load the public preview. Try reloading.</p>
          : !preview ? <p role="status">Loading {showPeople ? "public profiles" : "public posts"}…</p>
          : showPeople ? people.length ? (
            profileGrid(people)
          ) : <p>{query ? "No public profiles match your search." : "No public profiles are available yet."}</p>
            : posts.length ? (
              <div className="guest-posts">{posts.map((post) => (
                <article key={post.id}><h3>{post.username}</h3><p>{post.text}</p></article>
              ))}</div>
            ) : <p>{query ? "No public posts match your search." : "No public posts are available yet."}</p>}
      </section>
      <section className="guest-results" aria-label={showPeople ? "Dummy public profiles" : "Dummy public posts"}>
        <h2>Dummy data</h2>
        {showPeople ? profileGrid(sampleProfiles, true) : <div className="guest-posts">{samplePosts.filter((post) => post.audience === "public" && post.text.toLocaleLowerCase().includes(query)).map((post) => (
          <article key={post.id}><h3>{samplePeople.find(({ id }) => id === post.authorId)?.name ?? "Sample profile"}</h3><p>{post.text}</p></article>
        ))}</div>}
      </section>
      {selected ? (
        <Modal className="guest-profile" aria-labelledby="public-profile-name" onClose={() => setSelected(null)}>
          <button type="button" onClick={() => setSelected(null)}>Close</button>
          <img src={placeholderAvatar(selected.name)} alt="" />
          <h2 id="public-profile-name">{selected.name}</h2>
          {selected.dummy ? <p>Dummy profile</p> : null}
          <p>@{selected.username}</p>
          {selected.city ? <p>{selected.city}</p> : null}
        </Modal>
      ) : null}
    </>
  );
}
