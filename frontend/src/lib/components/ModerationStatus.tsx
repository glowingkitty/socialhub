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
import AccountFreeze from "./AccountFreeze";
import StatementOfReasons, { categoryLabel } from "./StatementOfReasons";
import { t } from "#lib/i18n";
import { longDate } from "#lib/moderation-copy";
import "./ModerationStatus.css";

const formatDate = (iso: string | null | undefined) => longDate(iso);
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

  if (failed) return <p className="moderation-status-empty" role="alert">{t("moderation.statusLoadError")}</p>;
  if (standing === undefined) return <p className="moderation-status-empty" role="status">{t("common.loading")}</p>;

  const strikes = standing?.strikes ?? [];
  const suspended = !!standing && (standing.suspended || future(standing.suspended_until));
  const paused = !!standing && !suspended && future(standing.public_posts_until);
  const notices = standing?.notices ?? [];
  const freeze = standing?.freeze;
  // The freeze says what happens next itself.
  const next = freeze ? "" : nextStepText(standing);
  const open = (notice: ModerationNotice) => {
    if (!notice.seen) void backend().posts.noticesSeen?.([notice.id]).catch(() => {});
    onNavigate?.();
    void goto(notice.link);
  };

  return (
    <div className="moderation-status" data-component="ModerationStatus">
      {freeze ? <AccountFreeze freeze={freeze}
        onReview={fixed === undefined && backend().posts.freezeReview ? async (note) => { await backend().posts.freezeReview!(note); void load(); } : async () => {}} /> : null}
      <section aria-labelledby="moderation-strikes-title">
        <h3 id="moderation-strikes-title">{t("moderation.strikes")}</h3>
        {!strikes.length ? <p className="moderation-status-empty" data-no-strikes>{t("moderation.noStrikes")}</p> : <>
          <p>{t("moderation.activeStrikes", { count: strikes.length })}</p>
          <ul className="moderation-strikes" aria-label={t("moderation.a11yActiveStrikes")}>
            {strikes.map((strike, index) => <li key={strike.id ?? index} data-strike={strike.id ?? index}>
              <p className="moderation-strike-head">
                <strong>{categoryLabel(strike.category)}</strong>
                <span>{t("moderation.strikeDates", { given: formatDate(strike.created_at), until: formatDate(strike.expires_at) })}</span>
              </p>
              {strikeSource(strike.source, strike.attempts_counted) ? <p className="moderation-strike-source">{strikeSource(strike.source, strike.attempts_counted)}</p> : null}
              {strike.statement
                ? <StatementOfReasons statement={strike.statement} noun="account" appeal={strike.appeal} appealDecidedAt={strike.appeal_decided_at} title={t("moderation.why")}
                  onAppeal={strike.post_id && !(freeze && strike.category === "threat") && backend().posts.appeal ? async () => { await backend().posts.appeal!(strike.post_id!); void load(); } : undefined} />
                : <p>{strike.reason}</p>}
            </li>)}
          </ul>
        </>}
        {next ? <p className="moderation-next" data-next-step>{next}</p> : null}
      </section>
      {(suspended && !freeze) || paused ? <section aria-labelledby="moderation-restrictions-title" data-restriction>
        <h3 id="moderation-restrictions-title">{t("moderation.restrictions")}</h3>
        {suspended
          ? <p>{standing?.review_pending
            ? future(standing?.suspended_until) ? t("moderation.suspendedReviewNotBefore", { date: formatDate(standing?.suspended_until) }) : t("moderation.suspendedReview")
            : t("moderation.suspendedUntil", { date: formatDate(standing?.suspended_until) })}</p>
          : <p>{t("moderation.publicPausedUntil", { date: formatDate(standing?.public_posts_until) })}</p>}
        {standing?.restrictions?.map((statement, index) => <StatementOfReasons key={index} statement={statement} noun="account" />)}
      </section> : null}
      {notices.length ? <section aria-labelledby="moderation-notices-title">
        <h3 id="moderation-notices-title">{t("moderation.hiddenPosts")}</h3>
        <ul className="moderation-notices" aria-label={t("moderation.a11yHiddenPostsComments")}>
          {notices.map((notice) => <li key={notice.id} data-notice={notice.id}>
            <p><strong>{t(notice.kind === "account_frozen" ? "moderation.noticeFrozen" : notice.kind === "comment_hidden" ? "moderation.noticeCommentHidden" : notice.kind === "message_strike" ? "moderation.noticeMessage" : "moderation.noticePostHidden")}</strong> · {formatDate(notice.created_at)}</p>
            {notice.kind === "account_frozen" ? <p>{t("moderation.categorySentence", { category: categoryLabel(notice.category) })}</p>
              : <p>{t("moderation.noticeReported", { category: categoryLabel(notice.category) })}</p>}
            {notice.kind === "post_hidden" ? <button type="button" className="button" onClick={() => open(notice)}>{t("moderation.seePostAppeal")}</button> : null}
          </li>)}
        </ul>
      </section> : null}
      <section aria-labelledby="moderation-rules-title">
        <h3 id="moderation-rules-title">{t("moderation.howStrikesWork")}</h3>
        <ul className="moderation-rules">
          {MODERATION_RULES.map((rule) => <li key={rule}>{t(rule)}</li>)}
        </ul>
        <p className="moderation-private">{t("moderation.strikesPrivate")}</p>
      </section>
    </div>
  );
}
