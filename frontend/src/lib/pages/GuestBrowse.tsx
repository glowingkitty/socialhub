import { useEffect, useState } from "react";
import { isDemoFiller } from "#lib/demo-filler";
import { API_URL } from "#lib/backend/mode";
import GuestIntro from "#lib/components/GuestIntro";
import { demo } from "#lib/demo";
import { useStore } from "#lib/store";
import type { Section } from "#lib/types";
import EventsPage from "./EventsPage";
import PeoplePage from "./PeoplePage";
import PostsPage from "./PostsPage";
import { registerPublicPostMedia, type PublicPost } from "#lib/backend/public-posts";
import SpacesPage from "./SpacesPage";
import ProfilePage from "./ProfilePage";
import "./GuestBrowse.css";

type Preview = { posts: PublicPost[] };

export default function GuestBrowse({ section, onSignup }: { section: Section; onSignup: () => void }) {
  useStore();
  const [preview, setPreview] = useState<Preview | null>(null);
  const [error, setError] = useState(false);
  const showPeople = section === "people";
  const showPosts = section === "posts";

  useEffect(() => {
    // People come from the public directory (PeoplePage, lib/public-directory.ts).
    if (!showPosts) return;
    const controller = new AbortController();
    fetch(`${API_URL}/public/preview`, { signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error("preview_unavailable");
        const data = await response.json() as Preview;
        if (controller.signal.aborted) return;
        data.posts.forEach(registerPublicPostMedia);
        setPreview(data);
        setError(false);
      })
      .catch(() => { if (!controller.signal.aborted) setError(true); });
    return () => controller.abort();
  }, [showPosts]);

  if (showPeople) return <>
    <GuestIntro onSignup={onSignup} hasGuestData={!!(demo.contacts.length || demo.conversations.length || demo.people.some((person) => person.connected && !isDemoFiller(person)))} />
    <PeoplePage inShell guestPreview={{ people: [], unavailable: false }} />
  </>;
  if (showPosts) return <PostsPage guestPreview={{ posts: preview?.posts ?? [], unavailable: error }} />;
  if (section === "events") return <EventsPage inShell />;
  if (section === "spaces") return <SpacesPage inShell />;
  // The same own-profile screen as an account; only data and actions differ.
  return <ProfilePage />;
}
