import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import { avatarSrc } from "#lib/media";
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
  useEffect(() => {
    let active = true;
    if (!loadPosts) return;
    void loadPosts(person.id).then(
      (list) => { if (active) setPosts(list); },
      () => { if (active) setFailed(true); },
    );
    return () => { active = false; };
  }, [person.id, loadPosts]);

  return (
    <section className="guest-profile">
      <button type="button" className="back" aria-label="Back to people" onClick={onBack}>‹ People</button>
      <img src={avatarSrc(person)} alt="" />
      <h2>{person.name}</h2>
      <p>@{person.handle}</p>
      {person.location && <p>{person.location}</p>}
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
