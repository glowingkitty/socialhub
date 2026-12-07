/**
 * Settings → Account and profile → Moderation status (owner decision, 30 Nov 2026): the only
 * place that lists strikes. Active strikes with when they end and their statements of reasons
 * (Appeal), restrictions with their end dates, hidden posts of the last 30 days, and the rules in
 * plain words. Strikes are private: the composer, posts and the profile never show them.
 */
import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import type { ModerationNotice, ModerationStanding } from "#lib/backend/types";
import { goto } from "#lib/router";
import { MODERATION_RULES, nextStepText, strikeSource } from "#lib/moderation-copy";
import StatementOfReasons, { categoryLabel } from "./StatementOfReasons";
import "./ModerationStatus.css";

const formatDate = (iso: string | null | undefined) => iso
  ? new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric" })
  : "";
const future = (iso: string | null | undefined) => !!iso && new Date(iso).getTime() > Date.now();

interface Props {
  /** Previews: a fixed standing (no backend calls). `null`: nothing to show without an account. */
  standing?: ModerationStanding | null;
  /** Opening a hidden post (closes the settings first). */
  onNavigate?: () => void;
}

export default function ModerationStatus({ standing: fixed, onNavigate }: Props) {
  const [standing, setStanding] = useState<ModerationStanding | null | undefined>(fixed);
  const [failed, setFailed] = useState(false);
  async function load() {
    if (fixed !== undefined) return;
    const api = backend().posts.moderation;
    if (!api) return setStanding(null);
    try {
      setStanding(await api());
      setFailed(false);
    } catch {
      setFailed(true);
    }
  }
  useEffect(() => { void load(); }, []);

  if (failed) return <p className="moderation-status-empty" role="alert">Couldn’t load your moderation status. Try again later.</p>;
  if (standing === undefined) return <p className="moderation-status-empty" role="status">Loading…</p>;

  const strikes = standing?.strikes ?? [];
  const suspended = !!standing && (standing.suspended || future(standing.suspended_until));
  const paused = !!standing && !suspended && future(standing.public_posts_until);
  const notices = standing?.notices ?? [];
  const next = nextStepText(standing);
  const open = (notice: ModerationNotice) => {
    if (!notice.seen) void backend().posts.noticesSeen?.([notice.id]).catch(() => {});
    onNavigate?.();
    void goto(notice.link);
  };

  return (
    <div className="moderation-status" data-component="ModerationStatus">
      <section aria-labelledby="moderation-strikes-title">
        <h3 id="moderation-strikes-title">Strikes</h3>
        {!strikes.length ? <p className="moderation-status-empty" data-no-strikes>No active strikes.</p> : <>
          <p>{strikes.length === 1 ? "1 active strike" : `${strikes.length} active strikes`}</p>
          <ul className="moderation-strikes" aria-label="Active strikes">
            {strikes.map((strike, index) => <li key={strike.id ?? index} data-strike={strike.id ?? index}>
              <p className="moderation-strike-head">
                <strong>{categoryLabel(strike.category)}</strong>
                <span>Given {formatDate(strike.created_at)} · Counts until {formatDate(strike.expires_at)}</span>
              </p>
              {strikeSource(strike.source, strike.attempts_counted) ? <p className="moderation-strike-source">{strikeSource(strike.source, strike.attempts_counted)}</p> : null}
              {strike.statement
                ? <StatementOfReasons statement={strike.statement} noun="account" appeal={strike.appeal} appealDecidedAt={strike.appeal_decided_at} title="Why"
                  onAppeal={strike.post_id && backend().posts.appeal ? async () => { await backend().posts.appeal!(strike.post_id!); void load(); } : undefined} />
                : <p>{strike.reason}</p>}
            </li>)}
          </ul>
        </>}
        {next ? <p className="moderation-next" data-next-step>{next}</p> : null}
      </section>
      {suspended || paused ? <section aria-labelledby="moderation-restrictions-title" data-restriction>
        <h3 id="moderation-restrictions-title">Restrictions</h3>
        {suspended
          ? <p>{standing?.review_pending
            ? `Posting and commenting are paused until a person has reviewed your account${future(standing?.suspended_until) ? `, not before ${formatDate(standing?.suspended_until)}` : ""}. Your account is not deleted.`
            : `Posting and commenting are paused until ${formatDate(standing?.suspended_until)}.`} You can still read posts and chat.</p>
          : <p>Public posting is paused until {formatDate(standing?.public_posts_until)}. Met and Close friends posts work as usual.</p>}
        {standing?.restrictions?.map((statement, index) => <StatementOfReasons key={index} statement={statement} noun="account" />)}
      </section> : null}
      {notices.length ? <section aria-labelledby="moderation-notices-title">
        <h3 id="moderation-notices-title">Hidden posts</h3>
        <ul className="moderation-notices" aria-label="Hidden posts and comments">
          {notices.map((notice) => <li key={notice.id} data-notice={notice.id}>
            <p><strong>{notice.kind === "comment_hidden" ? "A comment of yours was hidden" : "A post of yours was hidden"}</strong> · {formatDate(notice.created_at)}</p>
            <p>It was reported and breaks the community guidelines: {categoryLabel(notice.category)}.</p>
            {notice.kind === "post_hidden" ? <button type="button" className="button" onClick={() => open(notice)}>See the post and appeal</button> : null}
          </li>)}
        </ul>
      </section> : null}
      <section aria-labelledby="moderation-rules-title">
        <h3 id="moderation-rules-title">How strikes work</h3>
        <ul className="moderation-rules">
          {MODERATION_RULES.map((rule) => <li key={rule}>{rule}</li>)}
        </ul>
        <p className="moderation-private">Only you see your strikes. They are not shown on your profile or your posts.</p>
      </section>
    </div>
  );
}
