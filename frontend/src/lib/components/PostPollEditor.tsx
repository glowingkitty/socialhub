import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import type { PostPollDefinition } from "#lib/types";
import "./PostPoll.css";

export const blankQuestion = () => ({ prompt: "", options: ["", ""] });
type Question = PostPollDefinition["questions"][number];

interface Props {
  poll: PostPollDefinition;
  disabled?: boolean;
  requiresPublic?: boolean;
  onChange: (poll: PostPollDefinition) => void;
  onRemove: () => void;
}

export default function PostPollEditor({ poll, disabled, requiresPublic, onChange, onRemove }: Props) {
  function edit(index: number, question: Question) {
    onChange({ questions: poll.questions.map((item, position) => position === index ? question : item) });
  }

  return <section className="post-poll post-poll-editor" aria-label={t("posts.pollPoll")} data-component="PostPollEditor">
    {requiresPublic && <p role="status">{t("posts.pollPublic")}</p>}
    {poll.questions.map((question, index) => <fieldset key={index} disabled={disabled}>
      <legend>{t("posts.pollQuestion", { number: index + 1 })}</legend>
      <textarea rows={REFINED ? 1 : 2} maxLength={160} placeholder={REFINED ? t("posts.pollQuestion", { number: index + 1 }) : undefined} aria-label={t("posts.pollQuestion", { number: index + 1 })}
        value={question.prompt} onChange={(event) => edit(index, { ...question, prompt: event.currentTarget.value })} />
      {question.options.map((option, choice) => <div className="poll-editor-row" key={choice}>
        <input type="text" maxLength={80} placeholder={REFINED ? t("posts.pollOption", { number: choice + 1 }) : undefined}
          aria-label={t("posts.pollOption", { number: choice + 1 })} value={option}
          onChange={(event) => edit(index, { ...question, options: question.options.map((item, position) => position === choice ? event.target.value : item) })} />
        {question.options.length > 2 && <button type="button" className="button"
          aria-label={t("posts.pollRemoveOption", { number: choice + 1 })}
          onClick={() => edit(index, { ...question, options: question.options.filter((_, position) => position !== choice) })}>×</button>}
      </div>)}
      <div className="poll-editor-actions">
        {question.options.length < 6 && <button type="button" className="button"
          onClick={() => edit(index, { ...question, options: [...question.options, ""] })}>{t("posts.pollAddOption")}</button>}
        {poll.questions.length > 1 && <button type="button" className="button"
          onClick={() => onChange({ questions: poll.questions.filter((_, position) => position !== index) })}>{t("posts.pollRemoveQuestion", { number: index + 1 })}</button>}
      </div>
    </fieldset>)}
    <div className="poll-editor-actions">
      {poll.questions.length < 5 && <button type="button" className="button" disabled={disabled}
        onClick={() => onChange({ questions: [...poll.questions, blankQuestion()] })}>{t("posts.pollAddQuestion")}</button>}
      <button type="button" className="button" disabled={disabled} onClick={onRemove}>{t("posts.pollRemove")}</button>
    </div>
  </section>;
}
