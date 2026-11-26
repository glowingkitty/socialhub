import { useEffect, useState } from "react";
import { API_URL } from "#lib/backend/mode";
import GuestIntro from "#lib/components/GuestIntro";
import Modal from "#lib/Modal";
import { placeholderAvatar } from "#lib/contact-cards";
import { demo } from "#lib/demo";
import { useStore } from "#lib/store";
import type { Person, Section } from "#lib/types";
import EventsPage from "./EventsPage";
import PeoplePage from "./PeoplePage";
import PostsPage, { type GuestPublicPost } from "./PostsPage";
import SpacesPage from "./SpacesPage";
import "./GuestBrowse.css";

type PublicProfile = { id: string; username: string; name: string; city: string | null };
type Preview = { people: PublicProfile[]; posts: GuestPublicPost[] };

function displayPerson(profile: PublicProfile): Person {
  return {
    id: `public-preview:${profile.id}`, name: profile.name, handle: profile.username,
    location: profile.city ?? "", avatar: placeholderAvatar(profile.name), cover: "", tagline: "",
    about: "", connected: false, following: false, mutual: 0, interests: [],
  };
}

export default function GuestBrowse({ section, onSignup }: { section: Section; onSignup: () => void }) {
  useStore();
  const [preview, setPreview] = useState<Preview | null>(null);
  const [error, setError] = useState(false);
  const [selected, setSelected] = useState<Person | null>(null);
  const showPeople = section === "people";
  const showPosts = section === "posts";

  useEffect(() => {
    if (!showPeople && !showPosts) return;
    const controller = new AbortController();
    fetch(`${API_URL}/public/preview`, { signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error("preview_unavailable");
        setPreview(await response.json() as Preview);
        setError(false);
      })
      .catch(() => { if (!controller.signal.aborted) setError(true); });
    return () => controller.abort();
  }, [showPeople, showPosts]);

  if (showPeople) return <>
    <GuestIntro onSignup={onSignup} hasGuestData={!!(demo.contacts.length || demo.conversations.length)} />
    <PeoplePage inShell guestPreview={{ people: (preview?.people ?? []).map(displayPerson), onOpenPublic: setSelected, unavailable: error }} />
    {selected ? (
      <Modal className="guest-profile" aria-labelledby="public-profile-name" onClose={() => setSelected(null)}>
        <button type="button" onClick={() => setSelected(null)}>Close</button>
        <img src={selected.avatar} alt="" />
        <h2 id="public-profile-name">{selected.name}</h2>
        <p>@{selected.handle}</p>
        {selected.location ? <p>{selected.location}</p> : null}
      </Modal>
    ) : null}
  </>;
  if (showPosts) return <PostsPage guestPreview={{ posts: preview?.posts ?? [], unavailable: error }} />;
  if (section === "events") return <EventsPage inShell />;
  if (section === "spaces") return <SpacesPage inShell />;
  return <section className="guest-unavailable"><h1>Profile</h1><button className="button primary" onClick={onSignup}>Sign up</button></section>;
}
