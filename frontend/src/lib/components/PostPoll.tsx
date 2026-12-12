import { useEffect, useId, useState } from "react";
import { t } from "#lib/i18n";
import type { PostPollDefinition, PostPollResults } from "#lib/types";
import "./PostPoll.css";

interface Props {
  id: string;
  poll: PostPollDefinition;
  load: (id: string) => Promise<PostPollResults>;
  vote?: (id: string, answers: number[]) => Promise<PostPollResults>;
}

export default function PostPoll({ id, poll, load, vote }: Props) {
  const name = useId();
  const [results, setResults] = useState<PostPollResults>();
  const [answers, setAnswers] = useState<number[]>([]);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);
  const [error, setError] = useState<"load" | "vote">();
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let active = true;
    void load(id).then((next) => {
      if (!active) return;
      setResults(next);
      setAnswers(next.answers ?? []);
    }, () => {
      if (active) setError("load");
    });
    return () => { active = false; };
  }, [id, load, attempt]);

  async function submit() {
    if (!vote || saving) return;
    setSaving(true);
    setSaved(false);
    setError(undefined);
    try {
      const next = await vote(id, answers);
      setResults(next);
      setAnswers(next.answers ?? []);
      setSaved(true);
    } catch {
      setError("vote");
    } finally {
      setSaving(false);
    }
  }

  return <section className="post-poll" aria-label={t("posts.pollPoll")} data-component="PostPoll">
    {poll.questions.map((question, index) => <fieldset key={index} disabled={!results || saving}>
      <legend>{question.prompt}</legend>
      {question.options.map((option, choice) => {
        const tally = results?.totals[index]?.[choice];
        const count = tally === undefined ? null : <span className="poll-count">{t("posts.pollVotes", { count: tally })}</span>;
        return vote ? <label className="poll-option" key={choice}>
          <input type="radio" name={name + "-" + index} checked={answers[index] === choice}
            onChange={() => { setAnswers((previous) => {
              const next = [...previous];
              next[index] = choice;
              return next;
            }); setSaved(false); }} />
          <span>{option}</span>{count}
        </label> : <div className="poll-option" key={choice}><span>{option}</span>{count}</div>;
      })}
    </fieldset>)}
    {!results && !error && <p role="status">{t("posts.pollLoading")}</p>}
    {error === "load" && <div>
      <p role="alert">{t("posts.pollLoadError")}</p>
      <button type="button" className="button" onClick={() => { setError(undefined); setAttempt(attempt + 1); }}>{t("common.retry")}</button>
    </div>}
    {error === "vote" && <p role="alert">{t("posts.pollVoteError")}</p>}
    {saved && <p role="status">{t("posts.pollSaved")}</p>}
    {vote && results && <button type="button" className="button" onClick={() => void submit()}
      disabled={saving || !poll.questions.every((_, index) => Number.isInteger(answers[index])) || results.answers?.every((answer, index) => answer === answers[index])}>
      {saving ? t("posts.saving") : results.answers ? t("posts.pollUpdate") : t("posts.pollVote")}
    </button>}
  </section>;
}
