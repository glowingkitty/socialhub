import { lockdownState, refusedInLockdown } from "#lib/lockdown";
import { backend } from "#lib/backend";
import { useGuestAccount } from "#lib/backend/guest";
import { API_URL } from "#lib/backend/mode";
import { Fragment, lazy, Suspense, useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useStore } from "#lib/store";
import { useLocalValue } from "./component-state";
import "./PostComments.css";
import type { Comment, Post } from "#lib/types";
import { demo, notify, saveDemo } from "#lib/demo";
import { REFINED } from "#lib/refined";
import { avatarSrc } from "#lib/media";
import { formatPostTime, usePostClock } from "#lib/post-time";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import SectionHeader from "./SectionHeader";
import { FILLER_HINT } from "#lib/demo-filler";
import { DummyHint } from "./DummyLabel";
import ActionsMenu from "./ActionsMenu";
import Modal from "#lib/Modal";
import PostAudioRecorder from "./PostAudioRecorder";
import ReportSheet from "./ReportSheet";
import StatementOfReasons from "./StatementOfReasons";
import { blockPerson, isBlocked } from "#lib/blocks";
import { t } from "#lib/i18n";
import { limitMessage, quotaError } from "#lib/post-quota";
import { dayFirstDate } from "#lib/moderation-copy";

const EmojiPanel = lazy(() => import("./EmojiPanel"));

interface Props {
  post: Post;
  guestPublic?: boolean;
  /** Demo filler: its sample comments only, nothing loaded or sent. */
  dummy?: boolean;
  /** Refined design: the round close button beside the heading. */
  onClose?: () => void;
}

/** The picture beside a comment: yours, a known person's, else the one made from their key. */
function commentAvatar(comment: Comment) {
  if (comment.authorId === demo.me.id || (!comment.authorId && comment.author === demo.me.name)) return avatarSrc(demo.me);
  const known = demo.people.find((person) => comment.authorId ? person.id === comment.authorId : person.name === comment.author);
  return avatarSrc(known ?? { id: comment.authorId ?? comment.author, name: comment.author, avatar: "" });
}

/** Web addresses in a comment: `https://…`, `www.…` or a bare `name.tld/…`. */
const LINK = /\b((?:https?:\/\/|www\.)[^\s<>]+|[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}\/[^\s<>]*)/gi;

/**
 * Comment text with its links. Links from people who have met the post's author open (in a new
 * tab, marked as user content); from everyone else they stay plain, non-clickable text
 * (docs/specs/posting.md "Comments").
 */
export function CommentText({ text, links }: { text: string; links: boolean }) {
  const out: ReactNode[] = [];
  let last = 0;
  for (const match of text.matchAll(LINK)) {
    let url = match[0];
    // Sentence punctuation after a link is not part of it.
    const trail = url.match(/[.,;:!?)]+$/)?.[0] ?? "";
    if (trail) url = url.slice(0, -trail.length);
    const start = match.index ?? 0;
    if (start > last) out.push(text.slice(last, start));
    out.push(links
      ? <a key={start} href={/^https?:\/\//i.test(url) ? url : `https://${url}`} target="_blank" rel="noopener noreferrer nofollow ugc" data-comment-link>{url}</a>
      : <span key={start} className="comment-link-plain" data-comment-link-plain title={t("posts.commentPlainLinkHint")}>{url}</span>);
    last = start + url.length;
  }
  if (last < text.length) out.push(text.slice(last));
  return <>{out.map((part, index) => <Fragment key={index}>{part}</Fragment>)}</>;
}

/** A comment sent from this device that isn't in the list (yet): being checked, held or stopped. */
type LocalComment = Comment & { status: "pending" | "held" | "blocked" };

export default function PostComments({ post, guestPublic, dummy = false, onClose }: Props) {
  useStore();
  const now = usePostClock();
  const field = useRef<HTMLInputElement>(null);
  const [emoji, setEmoji] = useState(false);
  const [recording, setRecording] = useState(false);
  const section = useRef<HTMLElement>(null);
  const guestAccount = useGuestAccount();
  const inputId = useId();
  const replyRef = useLocalValue("");
  const [sending, setSending] = useState(false);
  const [publicReplies, setPublicReplies] = useState<Post["comments"] | null>(null);
  const [publicError, setPublicError] = useState(false);
  const [local, setLocal] = useState<LocalComment[]>([]);
  const [menu, setMenu] = useState<{ comment: Comment; x: number; y: number; opener: HTMLElement } | null>(null);
  const [dialog, setDialog] = useState<{ kind: "report" | "delete"; comment: Comment } | null>(null);
  const [deleting, setDeleting] = useState(false);
  const blockOnClose = useRef(false);
  const posts = backend().posts;
  const ownPost = post.authorId === demo.me.id;
  const own = (comment: Comment) => comment.authorId === demo.me.id || (!comment.authorId && comment.author === demo.me.name);

  useEffect(() => {
    if (!guestAccount || !guestPublic) return;
    const controller = new AbortController();
    setPublicReplies(null);
    setPublicError(false);
    fetch(`${API_URL}/public/posts/${encodeURIComponent(post.id)}/replies`, { signal: controller.signal })
      .then(async (response) => {
        if (!response.ok) throw new Error("replies_unavailable");
        const { replies } = await response.json() as { replies: Post["comments"] };
        if (!controller.signal.aborted) setPublicReplies(replies);
      })
      .catch(() => { if (!controller.signal.aborted) setPublicError(true); });
    return () => controller.abort();
  }, [guestAccount, guestPublic, post.id]);

  // Your own post that isn't public yet (being checked, waiting for a person, hidden, removed):
  // nobody can comment, so there is nothing to load. Say why instead of an error (owner bug,
  // 3 Dec 2026: Comments on a post waiting for review showed "404 unavailable").
  const closed = ownPost && post.status && post.status !== "published" ? closedCopy(post.status) : null;

  useEffect(() => {
    const replies = backend().posts.replies;
    if (guestAccount || dummy || !replies || closed) return;
    let active = true;
    void replies(post).then((comments) => {
      if (active) post.comments = comments;
    }, (error: Error) => { if (active) notify(error.message); });
    return () => { active = false; };
  }, [guestAccount, dummy, post, closed]);

  // A recording never keeps you here (owner, 25 Dec 2026): taking the recorder away discards it
  // and turns the microphone off, so every way out does that first, also during a closing motion.
  function close() {
    setRecording(false);
    onClose?.();
  }
  const closeNow = useRef(close);
  closeNow.current = close;
  useEffect(() => {
    if (!recording) return;
    const outside = (event: MouseEvent) => { if (!section.current?.contains(event.target as Node)) setRecording(false); };
    const escape = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      // The open post closes itself on Escape; in the list the comments do.
      if (section.current?.closest("dialog")) setRecording(false);
      else closeNow.current();
    };
    document.addEventListener("click", outside, true);
    document.addEventListener("keydown", escape);
    return () => {
      document.removeEventListener("click", outside, true);
      document.removeEventListener("keydown", escape);
    };
  }, [recording]);

  function comment(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const text = replyRef.current.trim();
    if (guestAccount || dummy || !text || sending) return;
    const form = event.currentTarget;
    if (post.audience === "public" && refusedInLockdown("comment", () => form.requestSubmit())) return;
    const { reply, replies } = backend().posts;
    if (!reply) {
      post.comments.push({ id: crypto.randomUUID(), author: demo.me.name, authorId: demo.me.id, text });
      replyRef.current = "";
      saveDemo();
      return;
    }
    setSending(true);
    // Public posts: the comment appears only after its check; until then it shows "Checking…".
    const pending: LocalComment = { id: `pending-${crypto.randomUUID()}`, author: demo.me.name, authorId: demo.me.id, text, status: "pending" };
    if (post.audience === "public") setLocal((list) => [...list, pending]);
    void reply(post, text)
      .then(async (result) => {
        replyRef.current = "";
        const status = result?.status ?? "published";
        setLocal((list) => {
          const rest = list.filter((entry) => entry.id !== pending.id);
          if (status === "blocked") return [...rest, { ...pending, id: result?.id ?? pending.id, status: "blocked", statement: result?.statement }];
          if (status === "held" || status === "pending_moderation") return [...rest, { ...pending, id: result?.id ?? pending.id, status: "held" }];
          return rest;
        });
        if (replies && status === "published") post.comments = await replies(post);
      })
      .catch(async (error: Error) => {
        setLocal((list) => list.filter((entry) => entry.id !== pending.id));
        const quota = quotaError(error);
        if (quota === "public_posts" || quota === "private_posts") {
          // A reply limit of the plan: say which one and when it opens again, from the fresh numbers.
          const fresh = await backend().posts.quota?.().catch(() => null);
          notify(limitMessage(quota, fresh ?? null));
          return;
        }
        notify(/rate_limited|429/.test(error.message) ? t("posts.commentRateLimited")
          : /account_suspended/.test(error.message) ? t("posts.commentSuspended") : error.message);
      })
      .finally(() => setSending(false));
  }

  const shown = guestPublic && guestAccount ? publicReplies : post.comments;
  // Comments from people you blocked are left out (lib/blocks.ts).
  const comments = shown?.filter((entry) => !isBlocked(entry.authorId)) ?? null;
  // Demo comments without the flag come from the sample network (met); accounts always carry it.
  const links = (entry: Comment) => entry.metAuthor !== false;
  const canMenu = !guestAccount && !dummy;
  const actionsFor = (entry: Comment) => [
    ...(!own(entry) && posts.reportPost ? [{ id: "report", icon: "report" as const, label: t("posts.reportComment"), danger: true, run: () => setDialog({ kind: "report", comment: entry }) }] : []),
    ...((ownPost || own(entry)) && posts.deleteComment ? [{ id: "delete", icon: "delete" as const, label: t("posts.deleteComment"), danger: true, run: () => setDialog({ kind: "delete", comment: entry }) }] : []),
  ];

  return (
    <section ref={section} aria-label={t("posts.a11yComments")} className="comments" data-component="PostComments">
      {REFINED ? <header className="comments-head">
        <SectionHeader icon="message-circle">{t("posts.commentsHeading")}</SectionHeader>
        {onClose ? <RoundButton icon="x" label={t("posts.a11yCloseComments")} onClick={close} /> : null}
      </header> : <h3 data-component="PostComments">{comments ? t("posts.commentsHeadingCount", { count: comments.length }) : t("posts.commentsHeading")}</h3>}
      <CommentList>
      {comments?.map((reply) => {
        const actions = canMenu ? actionsFor(reply) : [];
        return (
          <div key={reply.id} className="comment" data-comment-id={reply.id} data-component="PostComments">
            {REFINED ? <img className="comment-avatar" src={commentAvatar(reply)} alt="" width={40} height={40} /> : null}
            <p data-component="PostComments">
              <strong data-component="PostComments">{reply.author}{REFINED && reply.createdAt
                ? <time className="comment-time" dateTime={reply.createdAt}>{formatPostTime(Date.parse(reply.createdAt), now, true)}</time> : null}</strong>
              <span data-component="PostComments"><CommentText text={reply.text} links={links(reply)} />{reply.editedAt
                ? <small className="comment-edited" title={t("posts.commentEditedAt", { date: dayFirstDate(reply.editedAt, { day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", second: "2-digit" }) })}> {t("posts.editedMark")}</small> : null}</span>
            </p>
            {actions.length ? (
              <button type="button" className="comment-options" aria-label={t("posts.a11yCommentOptions", { name: reply.author })} aria-haspopup="menu"
                aria-expanded={menu?.comment.id === reply.id} data-component="PostComments"
                onClick={(event) => {
                  const box = event.currentTarget.getBoundingClientRect();
                  setMenu(menu?.comment.id === reply.id ? null : { comment: reply, x: box.right, y: box.bottom + 6, opener: event.currentTarget });
                }}>
                {REFINED ? <Lucide name="ellipsis" size={18} /> : <svg width="16" height="16" viewBox="0 0 18 18" aria-hidden="true"><circle cx="3.5" cy="9" r="1.6" fill="currentColor" /><circle cx="9" cy="9" r="1.6" fill="currentColor" /><circle cx="14.5" cy="9" r="1.6" fill="currentColor" /></svg>}
              </button>
            ) : null}
          </div>
        );
      })}
      {local.map((entry) => (
        <div key={entry.id} className="comment comment-local" data-comment-status={entry.status} data-component="PostComments">
          <p data-component="PostComments">
            <strong data-component="PostComments">{entry.author}</strong>
            <span data-component="PostComments">{entry.text}</span>
            <small className="comment-state" role="status">
              {entry.status === "pending" ? t("posts.commentChecking") : entry.status === "held" ? t("posts.commentHeld") : null}
            </small>
          </p>
          {entry.status === "blocked" ? (
            <div className="comment-blocked">
              {entry.statement ? <StatementOfReasons statement={entry.statement} noun="comment"
                onAppeal={posts.appeal && !entry.id.startsWith("pending-") ? async () => { await posts.appeal!(entry.id); } : undefined} />
                : <p>{t("posts.commentNotPublished")}</p>}
              <button type="button" className="text-button" onClick={() => setLocal((list) => list.filter((item) => item.id !== entry.id))}>{t("posts.dismiss")}</button>
            </div>
          ) : null}
        </div>
      ))}
      {closed ? <p role="status" className="muted comments-closed" data-component="PostComments">{closed}</p> : null}
      {!comments && !closed && <p role="status" className="muted" data-component="PostComments">
        {t(publicError ? "posts.commentsLoadError" : "posts.commentsLoading")}
      </p>}
      {comments?.length === 0 && !local.length && !closed && <p className="muted" data-component="PostComments">
        {t(guestAccount ? "posts.commentsEmptyGuest" : "posts.commentsEmpty")}
      </p>}
      </CommentList>
      {guestAccount ? (
        <button type="button" className="text-button comment-signup" onClick={() => guestAccount("signup")}>
          {t("posts.commentSignup")}
        </button>
      ) : dummy ? (
        <DummyHint>{FILLER_HINT.post}</DummyHint>
      ) : closed ? null : lockdownState.on && post.audience === "public" ? (
        /* No public comments in lockdown (docs/specs/lockdown.md LD-18): the field says why. */
        <button type="button" className="comment-field comment-field-off" onClick={() => refusedInLockdown("comment")}>{t("posts.addComment")}</button>
      ) : REFINED ? <>
        {recording ? /* A comment is text: the words go into the field, the recording itself isn't sent. */
          <PostAudioRecorder onClose={() => setRecording(false)} onRecorded={(clip, failed) => {
            setRecording(false);
            if (failed) { notify(t("posts.noSpeech")); return; }
            replyRef.current = [replyRef.current.trim(), clip.transcript.text].filter(Boolean).join(" ").slice(0, 1000);
            requestAnimationFrame(() => field.current?.focus());
          }} />
        : <form onSubmit={comment} className="comment-form">
          <span className="comment-field">
            <label htmlFor={inputId} className="sr-only">{t("posts.addComment")}</label>
            <input ref={field} id={inputId} placeholder={t("posts.addComment")} maxLength={1000} value={replyRef.current} autoComplete="off"
              onInput={(event) => { replyRef.current = event.currentTarget.value; }} />
            <button type="button" className="comment-emoji" aria-label={t("emoji.tabEmoji")} title={t("emoji.tabEmoji")} aria-expanded={emoji}
              aria-controls={emoji ? `${inputId}-emoji` : undefined} onClick={() => setEmoji(!emoji)}>
              <Lucide name={emoji ? "keyboard" : "smile"} size={20} />
            </button>
          </span>
          {replyRef.current.trim()
            ? <RoundButton type="submit" icon="send" label={t("posts.a11yPostComment")} tone="primary" size={48} disabled={sending} />
            : <RoundButton icon="mic" label={t("composer.recordAudio")} tone="primary" size={48} onClick={() => { setEmoji(false); setRecording(true); }} />}
        </form>}
        {emoji && !recording ? <Suspense fallback={null}>
          <EmojiPanel id={`${inputId}-emoji`} open stickers={false} keepFocus onSticker={() => {}} onEmoji={(char) => {
            const input = field.current;
            const text = replyRef.current;
            const start = input?.selectionStart ?? text.length;
            const next = text.slice(0, start) + char + text.slice(input?.selectionEnd ?? start);
            if (next.length > 1000) return;
            replyRef.current = next;
            requestAnimationFrame(() => input?.setSelectionRange(start + char.length, start + char.length));
          }} />
        </Suspense> : null}
      </> : (
        <form onSubmit={comment} data-component="PostComments">
          <label htmlFor={inputId} className="sr-only" data-component="PostComments">{t("posts.addComment")}</label>
          <input id={inputId} placeholder={t("posts.addCommentPlaceholder")} maxLength={1000} value={replyRef.current}
            onInput={(event) => { replyRef.current = event.currentTarget.value; }} data-component="PostComments" />
          <button disabled={sending || !replyRef.current.trim()} className="button primary" data-component="PostComments">
            {t("posts.commentPost")}
          </button>
        </form>
      )}
      {menu ? <ActionsMenu label={t("posts.a11yCommentOptionsMenu")} anchor={menu} opener={menu.opener} onClose={() => setMenu(null)} actions={actionsFor(menu.comment)} /> : null}
      {dialog?.kind === "report" ? (
        <ReportSheet noun="comment" encrypted={post.audience !== "public"} authorName={dialog.comment.author}
          report={(category) => posts.reportPost!({ id: dialog.comment.id, parent: post.id, text: dialog.comment.text }, category, false)}
          humanReview={(id) => posts.requestHumanReview!(id)}
          hide={() => posts.hide!({ id: dialog.comment.id, parent: post.id })}
          block={dialog.comment.authorId && dialog.comment.authorId !== demo.me.id ? () => { blockOnClose.current = true; } : undefined}
          onClose={(gone) => {
            const { comment: reported } = dialog;
            setDialog(null);
            if (blockOnClose.current && reported.authorId) blockPerson(reported.authorId);
            blockOnClose.current = false;
            if (gone) {
              post.comments = post.comments.filter((entry) => entry.id !== reported.id);
              saveDemo();
            }
          }} />
      ) : null}
      {dialog?.kind === "delete" ? (
        <Modal className="report-dialog" aria-label={t("posts.deleteComment")} onClose={() => setDialog(null)} data-component="ReportDialog">
          <h2>{t("posts.deleteCommentTitle")}</h2>
          <p className="report-disclosure">{own(dialog.comment) ? t("posts.deleteCommentOwn") : t("posts.deleteCommentOther", { name: dialog.comment.author })}</p>
          <div className="report-actions">
            <button type="button" className="button" onClick={() => setDialog(null)} disabled={deleting}>{t("posts.keepComment")}</button>
            <button type="button" className="button primary" disabled={deleting} onClick={async () => {
              setDeleting(true);
              try {
                await posts.deleteComment!(post, dialog.comment);
                post.comments = post.comments.filter((entry) => entry.id !== dialog.comment.id);
                setDialog(null);
                notify(t("posts.commentDeleted"));
              } catch {
                notify(t("posts.commentDeleteError"));
              } finally {
                setDeleting(false);
              }
            }}>{t(deleting ? "posts.deleting" : "posts.deleteComment")}</button>
          </div>
        </Modal>
      ) : null}
    </section>
  );
}

/** Refined design: the comments scroll on their own above the field. */
function CommentList({ children }: { children: ReactNode }) {
  return REFINED ? <div className="comment-list">{children}</div> : <>{children}</>;
}

/** Why comments are closed on your own post that isn't public yet (web and Apple share the copy). */
export function closedCopy(status: string): string {
  switch (status) {
    case "pending_moderation": return t("posts.closedChecking");
    case "held": return t("posts.closedHeld");
    case "awaiting_paid_answer": return t("posts.closedUnpublished");
    case "restricted": return t("posts.closedRestricted");
    case "removed": return t("posts.closedRemoved");
    case "blocked": return t("posts.closedBlocked");
    default: return t("posts.closedUnpublished");
  }
}
