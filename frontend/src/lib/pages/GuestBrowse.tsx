import { useEffect, useState } from "react";
import { isDemoFiller } from "#lib/demo-filler";
import { API_URL } from "#lib/backend/mode";
import GuestIntro from "#lib/components/GuestIntro";
import { panels, PUBLIC_PREVIEW_PROFILE_PREFIX } from "#lib/panels";
import { demo } from "#lib/demo";
import { rememberIdentityKey } from "#lib/generated-avatar";
import { useStore } from "#lib/store";
import type { Person, Section } from "#lib/types";
import EventsPage from "./EventsPage";
import PeoplePage from "./PeoplePage";
import PostsPage from "./PostsPage";
import { publicPhotoUrl, registerPublicPostMedia, type PublicPost } from "#lib/backend/public-posts";
import SpacesPage from "./SpacesPage";
import ProfilePage from "./ProfilePage";
import "./GuestBrowse.css";

type PublicProfile = { id: string; username: string; name: string; city: string | null; signing_public_key?: string; photo_version?: number | null };
type Preview = { people: PublicProfile[]; posts: PublicPost[] };

function displayPerson(profile: PublicProfile): Person {
  const id = PUBLIC_PREVIEW_PROFILE_PREFIX + profile.id;
  rememberIdentityKey(id, profile.signing_public_key);
  return {
    id, name: profile.name, handle: profile.username,
    location: profile.city ?? "", avatar: publicPhotoUrl(profile.id, profile.photo_version), cover: "", tagline: "",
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
        if (showPosts) data.posts.forEach(registerPublicPostMedia);
        setPreview(data);
        setError(false);
      })
      .catch(() => { if (!controller.signal.aborted) setError(true); });
    return () => controller.abort();
  }, [showPeople, showPosts]);

  if (showPeople) return <>
    <GuestIntro onSignup={onSignup} hasGuestData={!!(demo.contacts.length || demo.conversations.length || demo.people.some((person) => person.connected && !isDemoFiller(person)))} />
    <PeoplePage inShell guestPreview={{ people: Object.values(panels.publicProfiles), unavailable: error }} />
  </>;
  if (showPosts) return <PostsPage guestPreview={{ posts: preview?.posts ?? [], unavailable: error }} />;
  if (section === "events") return <EventsPage inShell />;
  if (section === "spaces") return <SpacesPage inShell />;
  // The same own-profile screen as an account; only data and actions differ.
  return <ProfilePage />;
}
