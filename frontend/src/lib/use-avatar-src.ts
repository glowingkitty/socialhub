/**
 * The picture source for one place (docs/specs/profile-images.md "Sizes"): `small` is the avatar
 * every person already carries; `medium` (the profile circle, People cards) and `large` (full
 * screen) are loaded once on demand by the real backend and cached. Until the bigger size is
 * there, and for demo people, generated avatars and media-off placeholders, the small source is
 * shown, so nothing waits or shifts.
 */
import { useEffect, useState } from "react";
import { backend } from "./backend";
import { avatarSrc } from "./media";
import type { ProfilePictureSize } from "./profile-picture-sizes";

type Pictured = { id: string; name: string; avatar: string };

export function useAvatarSrc(person: Pictured | undefined, size: ProfilePictureSize): string {
  const small = person ? avatarSrc(person) : "";
  // Only real accounts' pictures (object URLs from the core) have other sizes.
  const sized = size !== "small" && !!person?.avatar && small === person.avatar && small.startsWith("blob:");
  const key = sized ? `${person!.id}|${small}|${size}` : "";
  const [loaded, setLoaded] = useState<{ key: string; url: string } | null>(null);
  useEffect(() => {
    if (!key || size === "small") return;
    let live = true;
    void backend().profileImages?.sized(person!.id, small, size).then((url) => {
      if (live && url) setLoaded({ key, url });
    });
    return () => { live = false; };
  }, [key]);
  return loaded && loaded.key === key ? loaded.url : small;
}
