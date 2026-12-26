/**
 * The profile pictures in the full-screen viewer (docs/specs/profile-picture-history.md): the
 * pictures this viewer may see, current first, then past ones newest first. Swipe sideways, use
 * ‹ › or the arrow keys; "2 of 5" and, on past pictures, "From March 2026". Under the picture:
 * the heart with the count (your own: the count opens "Liked by"), the reply button on someone
 * else's picture, and on your own past pictures who may see it (Only me · People I've met ·
 * Everyone) and Delete. Lives inside AvatarViewer (the shared-element open/close).
 * Apple: ProfilePictureCarouselView in ProfilePictureCarouselViews.swift (logic: SocialHubKit ProfilePictures.swift).
 */
import { refusedInLockdown } from "#lib/lockdown";
import { useEffect, useId, useRef, useState, type KeyboardEvent, type Ref, type TouchEvent } from "react";
import { backend } from "#lib/backend";
import type { PictureVisibility, ProfilePicture } from "#lib/backend/types";
import { friendlyError } from "#lib/backend/errors";
import { notify } from "#lib/demo";
import { VISIBILITIES, likesLabel, pictureCounter, pictureFrom, showLikersLabel, usePictureImage, visibilityLabel } from "#lib/profile-pictures";
import { t } from "#lib/i18n";
import { animateLike } from "./like-motion";
import PictureLikers from "./PictureLikers";
import ProfileZoomImage from "./ProfileZoomImage";
import "./ProfilePictureCarousel.css";

export default function ProfilePictureCarousel({ personId, own, pictures, alt, onChange, onReply, current }: {
  /** "me" or a person id. */
  personId: string;
  own: boolean;
  pictures: ProfilePicture[];
  alt: string;
  /** The list changed (a like, a visibility, a deleted picture). */
  onChange: (next: ProfilePicture[]) => void;
  /** Someone else's picture: open the chat with it quoted (absent: no reply button). */
  onReply?: (picture: ProfilePicture) => void;
  /** Shown instead of the loaded image for the current picture (already on screen, no flash). */
  current?: string;
}) {
  const [index, setIndex] = useState(0);
  const [likers, setLikers] = useState<ProfilePicture | null>(null);
  const [busy, setBusy] = useState(false);
  const statusId = useId();
  const touch = useRef<{ x: number; y: number } | null>(null);
  const heart = useRef<SVGSVGElement>(null);
  const burst = useRef<HTMLSpanElement>(null);
  const count = useRef<HTMLSpanElement>(null);
  const safeIndex = Math.min(index, Math.max(0, pictures.length - 1));
  const picture = pictures[safeIndex];
  const loaded = usePictureImage(personId, picture, "large");
  const src = picture?.current && current ? current : loaded;
  useEffect(() => {
    if (index !== safeIndex) setIndex(safeIndex);
  }, [index, safeIndex]);

  function go(step: number) {
    const next = safeIndex + step;
    if (next < 0 || next >= pictures.length) return false;
    setIndex(next);
    return true;
  }
  function onKeyDown(event: KeyboardEvent) {
    if ((event.target as Element).closest("input,textarea,[role=radiogroup]")) return;
    if (event.key === "ArrowLeft" && go(-1)) event.preventDefault();
    if (event.key === "ArrowRight" && go(1)) event.preventDefault();
  }
  function onTouchStart(event: TouchEvent) {
    touch.current = event.touches.length === 1 && !(event.target as Element).closest("button,input,.profile-zoom-stage[data-zoom]:not([data-zoom='1'])")
      ? { x: event.touches[0].clientX, y: event.touches[0].clientY } : null;
  }
  function onTouchEnd(event: TouchEvent) {
    const start = touch.current;
    touch.current = null;
    if (!start) return;
    const { clientX, clientY } = event.changedTouches[0];
    const dx = clientX - start.x;
    if (Math.abs(dx) > 50 && Math.abs(clientY - start.y) < 60 && go(dx < 0 ? 1 : -1)) event.stopPropagation();
  }

  function replace(changed: ProfilePicture | null, id: string) {
    onChange(changed ? pictures.map((p) => (p.id === id ? changed : p)) : pictures.filter((p) => p.id !== id));
  }
  async function like() {
    const api = backend().profilePictures;
    if (!api || !picture || busy) return;
    // The owner sees who liked a picture.
    if (!picture.liked && refusedInLockdown("picture", () => void like())) return;
    const liked = !picture.liked;
    const before = picture;
    replace({ ...picture, liked, likes: Math.max(0, picture.likes + (liked ? 1 : -1)) }, picture.id);
    animateLike({ heart: heart.current, burst: burst.current, count: count.current }, liked);
    try {
      await api.like(picture.id, liked);
    } catch (error) {
      replace(before, before.id);
      notify(friendlyError(error, t("pictures.likeFailed")));
    }
  }
  async function setVisibility(visibility: PictureVisibility) {
    const api = backend().profilePictures;
    if (!api || !picture || busy || picture.visibility === visibility) return;
    setBusy(true);
    const before = picture;
    replace({ ...picture, visibility }, picture.id);
    try {
      await api.setVisibility(picture.id, visibility);
    } catch (error) {
      replace(before, before.id);
      notify(friendlyError(error, t("pictures.visibilityFailed")));
    } finally {
      setBusy(false);
    }
  }
  async function remove() {
    const api = backend().profilePictures;
    if (!api || !picture || busy) return;
    setBusy(true);
    try {
      await api.remove(picture.id);
      replace(null, picture.id);
      notify(t("pictures.deleted"));
    } catch (error) {
      notify(friendlyError(error, t("pictures.deleteFailed")));
    } finally {
      setBusy(false);
    }
  }

  if (!picture) return <p className="av-empty ppc-empty" data-component="ProfilePictureCarousel">{t("pictures.noPast")}</p>;
  const past = !picture.current;
  const ownPast = own && past;
  return (
    <div className="ppc" data-component="ProfilePictureCarousel" data-index={safeIndex} data-picture={picture.id}
      onKeyDown={onKeyDown} onTouchStart={onTouchStart} onTouchEnd={onTouchEnd}>
      {src ? <ProfileZoomImage key={`${picture.id}|${src}`} src={src} alt={alt} /> : <span data-avatar-pending hidden />}
      {pictures.length > 1 ? (
        <>
          <button type="button" className="ppc-nav ppc-prev av-chrome" aria-label={t("pictures.previous")} disabled={safeIndex === 0}
            onClick={() => go(-1)} data-component="ProfilePictureCarousel">‹</button>
          <button type="button" className="ppc-nav ppc-next av-chrome" aria-label={t("pictures.next")} disabled={safeIndex === pictures.length - 1}
            onClick={() => go(1)} data-component="ProfilePictureCarousel">›</button>
        </>
      ) : null}
      <div className="av-bottom av-chrome ppc-bottom" data-component="ProfilePictureCarousel">
        <p className="ppc-where" id={statusId} aria-live="polite" data-component="ProfilePictureCarousel">
          {pictures.length > 1 ? <span>{pictureCounter(safeIndex, pictures.length)}</span> : null}
          {past ? <span>{pictureFrom(picture)}</span> : null}
        </p>
        {pictures.length > 1 ? (
          <div className="ppc-dots" aria-hidden="true" data-component="ProfilePictureCarousel">
            {pictures.map((p, i) => <span key={p.id} data-active={i === safeIndex || undefined} />)}
          </div>
        ) : null}
        <div className="ppc-actions" data-component="ProfilePictureCarousel">
          {own ? (
            <button type="button" className="ppc-likes" onClick={() => setLikers(picture)} disabled={!picture.likes}
              aria-label={showLikersLabel(picture.likes)} data-component="ProfilePictureCarousel">
              <HeartIcon /> <span>{likesLabel(picture.likes)}</span>
            </button>
          ) : (
            <button type="button" className={["ppc-like", picture.liked ? "liked" : ""].filter(Boolean).join(" ")}
              aria-label={picture.liked ? t("pictures.unlike") : t("pictures.like")} aria-pressed={picture.liked}
              onClick={() => void like()} data-component="ProfilePictureCarousel">
              <span className="heart-wrap">
                <span ref={burst} className="like-burst" aria-hidden="true" />
                <HeartIcon ref={heart} />
              </span>
              <span ref={count} className="like-count">{picture.likes}</span>
            </button>
          )}
          {onReply ? (
            <button type="button" className="ppc-reply" aria-label={t("pictures.replyA11y")} onClick={() => onReply(picture)}
              data-component="ProfilePictureCarousel">
              <BubbleIcon /> <span>{t("pictures.reply")}</span>
            </button>
          ) : null}
        </div>
        {ownPast ? (
          <div className="ppc-owner" data-component="ProfilePictureCarousel">
            <div className="ppc-visibility" role="radiogroup" aria-label={t("pictures.whoCanSee")} data-component="ProfilePictureCarousel">
              {VISIBILITIES.map((value) => (
                <button key={value} type="button" role="radio" aria-checked={picture.visibility === value} disabled={busy}
                  className="button outline" aria-pressed={picture.visibility === value}
                  onClick={() => void setVisibility(value)} data-component="ProfilePictureCarousel">{visibilityLabel(value)}</button>
              ))}
            </div>
            <button type="button" className="button outline ppc-delete" aria-label={t("pictures.deleteA11y")} disabled={busy}
              onClick={() => void remove()} data-component="ProfilePictureCarousel">{t("pictures.delete")}</button>
          </div>
        ) : null}
      </div>
      {likers ? <PictureLikers picture={likers} onClose={() => setLikers(null)} /> : null}
    </div>
  );
}

function HeartIcon({ ref }: { ref?: Ref<SVGSVGElement> }) {
  return (
    <svg ref={ref} className="heart" width="24" height="22" viewBox="0 0 24 22" aria-hidden="true">
      <path d="M12 20.3 10.6 19C5.4 14.4 2 11.3 2 7.5A5.4 5.4 0 0 1 7.5 2c1.7 0 3.4.8 4.5 2.1A6 6 0 0 1 16.5 2 5.4 5.4 0 0 1 22 7.5c0 3.8-3.4 6.9-8.6 11.5L12 20.3Z" />
    </svg>
  );
}
/** A speech bubble (original outline). */
function BubbleIcon() {
  return (
    <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" aria-hidden="true">
      <path d="M4 5.5A2.5 2.5 0 0 1 6.5 3h11A2.5 2.5 0 0 1 20 5.5v8a2.5 2.5 0 0 1-2.5 2.5H10l-4.5 4v-4h0A1.5 1.5 0 0 1 4 14.5z" />
    </svg>
  );
}
