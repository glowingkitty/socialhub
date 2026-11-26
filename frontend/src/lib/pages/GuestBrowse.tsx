import { useEffect, useState } from "react";
import { API_URL } from "#lib/backend/mode";
import GuestIntro from "#lib/components/GuestIntro";
import { panels } from "#lib/panels";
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
  const showPeople = section === "people";
  const showPosts = section === "posts";

  useEffect(() => {
    if (!showPeople && !showPosts) return;
    const controller = new AbortController();
    fetch(`${API_URL}/public/preview`, { signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error("preview_unavailable");
        const data = await response.json() as Preview;
        if (controller.signal.aborted) return;
        if (showPeople) {
          panels.publicProfiles = Object.fromEntries(data.people.map(displayPerson).map((person) => [person.id, person]));
        }
        setPreview(data);
        setError(false);
      })
      .catch(() => { if (!controller.signal.aborted) setError(true); });
    return () => controller.abort();
  }, [showPeople, showPosts]);

  if (showPeople) return <>
    <GuestIntro onSignup={onSignup} hasGuestData={!!(demo.contacts.length || demo.conversations.length)} />
    <PeoplePage inShell guestPreview={{ people: Object.values(panels.publicProfiles), unavailable: error }} />
  </>;
  if (showPosts) return <PostsPage guestPreview={{ posts: preview?.posts ?? [], unavailable: error }} />;
  if (section === "events") return <EventsPage inShell />;
  if (section === "spaces") return <SpacesPage inShell />;
  return <section className="guest-unavailable"><h1>Profile</h1><button className="button primary" onClick={onSignup}>Sign up</button></section>;
}
