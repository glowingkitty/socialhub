import { t } from "#lib/i18n";
import { useEffect, useRef, useState, type KeyboardEvent } from "react";
import { GATHERING_SUGGESTIONS, categoryInterests, interestCategories, searchInterests, curatedFor, customKey, interestLabel, matchKey, normalizeTag, tagProblem } from "#lib/interests";
import { exactTagAlias, loadTagAliases, loadTagMatcher, TAG_LIMIT, type TagAliases } from "#lib/tag-suggestions";
import "./TagEditor.css";

export function useTags(initial: string[], title: string, description: string, open = true) {
  const [added, setAdded] = useState(initial);
  const [aliases, setAliases] = useState<TagAliases>({});
  const [removed, setRemoved] = useState<string[]>([]);
  const [match, setMatch] = useState<Awaited<ReturnType<typeof loadTagMatcher>> | null>(null);
  useEffect(() => {
    if (!open) return;
    let active = true;
    void Promise.all([loadTagMatcher(navigator.languages), loadTagAliases(navigator.languages)]).then(([matcher, vocabulary]) => {
      if (!active) return;
      setMatch(() => matcher);
      setAliases(vocabulary);
    }).catch(() => { /* Manual tags stay available if a dictionary could not be loaded. */ });
    return () => { active = false; };
  }, [open]);
  const excluded = new Set([...removed, ...added].map(matchKey));
  const suggested = (match?.(title, description) ?? []).filter((id) => !excluded.has(id))
    .slice(0, Math.max(0, TAG_LIMIT - added.length));
  return {
    tags: [...added, ...suggested],
    aliases,
    selection: { added, removed },
    restore(selection?: { added: string[]; removed: string[] }) {
      setAdded(selection?.added ?? []);
      setRemoved(selection?.removed ?? []);
    },
    suggested,
    add(key: string) {
      setAdded((current) => [...current, key]);
      setRemoved((current) => current.filter((entry) => matchKey(entry) !== matchKey(key)));
    },
    remove(key: string) {
      setAdded((current) => current.filter((entry) => matchKey(entry) !== matchKey(key)));
      setRemoved((current) => [...current, key]);
    },
    reset() { setAdded([]); setRemoved([]); },
  };
}

export default function TagEditor({ tags, suggested, aliases, selection, add, remove, gathering = false }: ReturnType<typeof useTags> & { gathering?: boolean }) {
  const input = useRef<HTMLInputElement>(null);
  const [value, setValue] = useState("");
  const [error, setError] = useState("");
  const [expanded, setExpanded] = useState(false);
  const [category, setCategory] = useState(() => interestCategories()[0]?.id ?? "");
  const choices = !gathering ? [] : value.trim() ? searchInterests(value).map(({ id }) => id)
    : expanded ? categoryInterests(category) : GATHERING_SUGGESTIONS;
  function addTag() {
    const name = normalizeTag(value);
    const problem = tagProblem(name);
    if (problem) return setError(problem);
    const key = curatedFor(name) ?? exactTagAlias(name, aliases) ?? customKey(name);
    pick(key);
  }

  function pick(key: string) {
    if (tags.some((entry) => matchKey(entry) === matchKey(key))) return setError(t("interests.duplicateTag"));
    if (selection.added.length >= TAG_LIMIT) return setError(t("interests.tagLimit", { count: TAG_LIMIT }));
    input.current?.focus({ preventScroll: true });
    add(key);
    setValue("");
    setError("");
  }
  function handleKey(event: KeyboardEvent<HTMLInputElement>) {
    if (event.key !== "Enter") return;
    event.preventDefault();
    addTag();
  }
  return (
    <fieldset className="tag-editor">
      <legend>{t("interests.tags")}</legend>
      {tags.length ? <ul aria-label={t("interests.itemTags")}>
        {tags.map((key) => {
          const label = interestLabel(key);
          return <li key={key} data-suggested={suggested.includes(key) || undefined}>
            <button type="button" aria-label={t("interests.removeTag", { label })} onClick={() => { input.current?.focus({ preventScroll: true }); remove(key); }}>{label} ×</button>
          </li>;
        })}
      </ul> : null}
      {suggested.length ? <p>{t("interests.tagsSuggested")}</p> : null}
      <div className="tag-editor-input">
        <input ref={input} aria-label={t(gathering ? "interests.searchLabel" : "interests.tagPrompt")} type={gathering ? "search" : "text"} value={value} maxLength={40} onKeyDown={handleKey}
          onChange={(event) => { setValue(event.target.value); setError(""); }} />
        <button type="button" className="button outline" disabled={!value.trim()} onClick={addTag}>{t("interests.addTag")}</button>
      </div>
      {gathering && expanded && !value.trim() && <div className="tag-suggestions">
        {interestCategories().map((entry) => <button key={entry.id} type="button" className="button outline"
          aria-pressed={category === entry.id} onClick={() => setCategory(entry.id)}>{entry.label}</button>)}
      </div>}
      {gathering && <div className="tag-suggestions" role="group" aria-label={t("interests.a11ySuggested")}>
        {choices.filter((key) => !tags.includes(key)).map((key) => <button key={key} type="button" className="button outline"
          onClick={() => pick(key)}>{interestLabel(key)}</button>)}
      </div>}
      {gathering && !value.trim() && <button type="button" className="button outline" aria-expanded={expanded}
        onClick={() => setExpanded(!expanded)}>{t(expanded ? "common.showLess" : "interests.showAll")}</button>}
      {error ? <p role="alert">{error}</p> : null}
    </fieldset>
  );
}
