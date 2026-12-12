import { useId, useState } from "react";
import {
  GATHERING_SUGGESTIONS, addInterest, categoryInterests, curatedFor, customKey, customText, interestCategories, interestLabel, isCustom,
  matchKey, MAX_CUSTOM_TAGS, MAX_GATHERING_INTERESTS, MAX_INTERESTS, normalizeTag, searchInterests, tagProblem,
  type OwnInterest,
} from "#lib/interests";
import { friendlyError } from "#lib/backend/errors";
import { t, useLanguage } from "#lib/i18n";
import { GlobeGlyph, LockGlyph } from "./InterestGlyphs";
import "./InterestPicker.css";

/** The guidelines check of a custom tag (the server asks Jev; the demo uses a local stand-in). */
export type TagCheck = { ok: true; curated?: string; tag?: string } | { ok: false; reason: string; strike?: boolean };

interface Props {
  value: OwnInterest[];
  onChange: (next: OwnInterest[]) => void;
  /** `gathering`: curated tags of an event or space (no visibility, no own tags, at most 5). */
  mode?: "profile" | "gathering";
  /** Public interests need an account; a guest's interests are private only. */
  allowPublic?: boolean;
  /** Runs before a custom tag is added, or before one becomes public. */
  checkTag?: (tag: string, visibility: OwnInterest["visibility"]) => Promise<TagCheck>;
  /** Start with this search (previews). */
  initialQuery?: string;
  initialCategory?: string;
  /** People profile setup edits one audience at a time. */
  audience?: OwnInterest["visibility"];
}

/**
 * Pick interests: search the curated list (labels and synonyms: "bouldering" finds Climbing),
 * browse by category, choose public or private for each one, and add up to five of your own
 * tags, each checked against the community guidelines before it is added.
 */
export default function InterestPicker({ value, onChange, mode = "profile", allowPublic = true, checkTag, initialQuery = "", initialCategory, audience }: Props) {
  useLanguage();
  const id = useId();
  const gathering = mode === "gathering";
  const categories = interestCategories();
  const [expanded, setExpanded] = useState(false);
  const [query, setQuery] = useState(initialQuery);
  const [category, setCategory] = useState(initialCategory ?? categories[0]?.id ?? "");
  const [busy, setBusy] = useState("");
  const [message, setMessage] = useState<{ text: string; alert: boolean } | null>(null);
  const curatedCount = value.filter((item) => !isCustom(item.key)).length;
  const customCount = value.length - curatedCount;
  const limit = gathering ? MAX_GATHERING_INTERESTS : MAX_INTERESTS;
  const selected = new Set(value.map((item) => matchKey(item.key)));
  const defaultVisibility: OwnInterest["visibility"] = audience ?? (gathering || allowPublic ? "public" : "private");

  const trimmed = normalizeTag(query);
  const results = searchInterests(trimmed);
  const exact = trimmed ? curatedFor(trimmed) : undefined;
  const canAddCustom = !gathering && !!checkTag && !!trimmed && !exact &&
    !value.some((item) => isCustom(item.key) && matchKey(item.key) === matchKey(customKey(trimmed)));

  function toggle(key: string) {
    setMessage(null);
    if (selected.has(matchKey(key))) {
      onChange(value.filter((item) => matchKey(item.key) !== matchKey(key)));
      return;
    }
    if (gathering && value.length >= limit) {
      setMessage({ text: t("interests.limitGathering", { count: limit }), alert: true });
      return;
    }
    const next = addInterest(value, key, defaultVisibility);
    if (next.problem) setMessage({ text: next.problem, alert: true });
    else {
      onChange(next.list);
      setMessage({ text: t("interests.added", { label: interestLabel(key) }), alert: false });
    }
  }

  async function addCustom() {
    const problem = tagProblem(trimmed);
    if (problem) return setMessage({ text: problem, alert: true });
    if (customCount >= MAX_CUSTOM_TAGS) return setMessage({ text: t("interests.tooManyCustomTags", { count: MAX_CUSTOM_TAGS }), alert: true });
    // Your own tags start private: only people you've met see them until you make one public.
    const visibility: OwnInterest["visibility"] = audience ?? "private";
    setBusy(trimmed);
    setMessage({ text: t("interests.checkingTag"), alert: false });
    try {
      const result = await checkTag!(trimmed, visibility);
      if (!result.ok) return setMessage({ text: result.reason, alert: true });
      const key = result.curated ? result.curated : customKey(result.tag ?? trimmed);
      const next = addInterest(value, key, result.curated ? defaultVisibility : visibility);
      if (next.problem) return setMessage({ text: next.problem, alert: true });
      onChange(next.list);
      setQuery("");
      setMessage({ text: t(result.curated ? "interests.added" : "interests.addedOwnTag", { label: interestLabel(key) }), alert: false });
    } catch (error) {
      setMessage({ text: friendlyError(error, t("interests.checkFailed")), alert: true });
    } finally {
      setBusy("");
    }
  }

  async function setVisibility(item: OwnInterest, visibility: OwnInterest["visibility"]) {
    setMessage(null);
    if (visibility === "public" && isCustom(item.key) && checkTag) {
      // Making your own tag public checks it again for public use (repeated rejections can count against the account; see Settings → Moderation status).
      setBusy(item.key);
      try {
        const result = await checkTag(customText(item.key), "public");
        if (!result.ok) return setMessage({ text: result.reason, alert: true });
      } catch (error) {
        return setMessage({ text: friendlyError(error, t("interests.checkFailed")), alert: true });
      } finally {
        setBusy("");
      }
    }
    const rest = value.filter((entry) => entry.key !== item.key || entry.visibility !== item.visibility);
    onChange(rest.some((entry) => matchKey(entry.key) === matchKey(item.key) && entry.visibility === visibility)
      ? rest : [...rest, { ...item, visibility }]);
    setMessage({ text: t(visibility === "public" ? "interests.nowPublic" : "interests.nowPrivate", { label: interestLabel(item.key) }), alert: false });
  }

  const option = (key: string, via?: string) => {
    const on = selected.has(matchKey(key));
    return (
      <li key={key}>
        <button type="button" className="ip-option" aria-pressed={on} onClick={() => toggle(key)} data-interest={key} data-component="InterestPicker">
          <span>{interestLabel(key)}</span>
          {via ? <small>{t("interests.matchesSynonym", { text: via })}</small> : null}
        </button>
      </li>
    );
  };

  return (
    <div className={["interest-picker", gathering ? "gathering" : ""].filter(Boolean).join(" ")} data-component="InterestPicker">
      <p className="ip-count" data-component="InterestPicker">
        {gathering ? t("interests.countGathering", { count: value.length, limit })
          : t("interests.countProfile", { count: curatedCount, limit: MAX_INTERESTS, custom: customCount, customLimit: MAX_CUSTOM_TAGS })}
      </p>
      {value.length ? (
        <ul className="ip-selected" aria-label={gathering ? t("interests.a11yChosen") : t("interests.a11yYours")} data-component="InterestPicker">
          {value.map((item) => {
            const label = interestLabel(item.key);
            const isPublic = item.visibility === "public";
            return (
              <li key={gathering ? item.key : item.visibility + ":" + item.key} className="ip-item" data-interest={item.key} data-visibility={gathering ? undefined : item.visibility} data-component="InterestPicker">
                <span className="ip-item-label">{label}{isCustom(item.key) ? <small> {t("interests.yourTagMarker")}</small> : null}</span>
                {gathering || audience ? null : (
                  <button type="button" className="ip-visibility" disabled={!!busy || (!isPublic && !allowPublic)}
                    aria-label={t(isPublic ? "interests.a11yMakePrivate" : "interests.a11yMakePublic", { label })}
                    title={!allowPublic ? t("interests.publicNeedsAccount") : undefined}
                    onClick={() => void setVisibility(item, isPublic ? "private" : "public")} data-component="InterestPicker">
                    {isPublic ? <GlobeGlyph /> : <LockGlyph />}
                    <span>{busy === item.key ? t("interests.checking") : isPublic ? t("interests.public") : t("interests.private")}</span>
                  </button>
                )}
                <button type="button" className="ip-remove" aria-label={t("interests.a11yRemove", { label })} disabled={!!busy}
                  onClick={() => { onChange(value.filter((entry) => entry.key !== item.key || entry.visibility !== item.visibility)); setMessage({ text: t("interests.removed", { label }), alert: false }); }}
                  data-component="InterestPicker">×</button>
              </li>
            );
          })}
        </ul>
      ) : gathering ? null : (
        <p className="ip-empty" data-component="InterestPicker">{gathering ? t("interests.emptyGathering") : t("interests.emptyProfile")}</p>
      )}
      {gathering || audience ? null : (
        <p className="ip-legend" data-component="InterestPicker">
          <span><GlobeGlyph /> {t("interests.legendPublic")}</span>
          <span><LockGlyph /> {t("interests.legendPrivate")}</span>
        </p>
      )}
      <label className="ip-search" data-component="InterestPicker">
        <span>{t("interests.searchLabel")}</span>
        <input type="search" value={query} maxLength={60} placeholder={gathering ? t("interests.searchPlaceholderGathering") : t("interests.searchPlaceholder")}
          aria-describedby={`${id}-status`} autoComplete="off" enterKeyHint="done"
          onChange={(event) => { setQuery(event.currentTarget.value); setMessage(null); }}
          onKeyDown={(event) => {
            if (event.key !== "Enter") return;
            event.preventDefault();
            if (results[0] && (exact || !canAddCustom)) toggle(results[0].id);
            else if (canAddCustom && !busy) void addCustom();
          }} />
      </label>
      <p id={`${id}-status`} role={message?.alert ? "alert" : "status"} className={["ip-message", message?.alert ? "alert" : ""].filter(Boolean).join(" ")} data-component="InterestPicker">
        {message?.text ?? ""}
      </p>
      {trimmed ? (
        <>
          <ul className="ip-options" aria-label={t("interests.a11yMatching", { query: trimmed })} data-component="InterestPicker">
            {results.map(({ id: key, via }) => option(key, via))}
          </ul>
          {!results.length && !canAddCustom ? <p className="ip-empty" data-component="InterestPicker">{t("interests.noMatch", { query: trimmed })}</p> : null}
          {canAddCustom ? (
            <button type="button" className="button outline ip-add-custom" disabled={!!busy || customCount >= MAX_CUSTOM_TAGS} onClick={() => void addCustom()} data-component="InterestPicker">
              {busy === trimmed ? t("interests.checking") : t("interests.addOwnTag", { tag: trimmed })}
            </button>
          ) : null}
          {canAddCustom ? (
            <p className="ip-hint" data-component="InterestPicker">
              {customCount >= MAX_CUSTOM_TAGS ? t("interests.ownTagsFull", { count: MAX_CUSTOM_TAGS })
                : t("interests.ownTagsHint")}
            </p>
          ) : null}
        </>
      ) : gathering && !expanded ? (
        <ul className="ip-options" aria-label={t("interests.a11ySuggested")} data-component="InterestPicker">
          {GATHERING_SUGGESTIONS.map((key) => option(key))}
        </ul>
      ) : (
        <>
          <div className="ip-categories" role="group" aria-label={t("interests.a11yCategories")} data-component="InterestPicker">
            {categories.map((entry) => (
              <button key={entry.id} type="button" aria-pressed={category === entry.id} onClick={() => setCategory(entry.id)} data-component="InterestPicker">
                {entry.label}
              </button>
            ))}
          </div>
          <ul className="ip-options" aria-label={categories.find((entry) => entry.id === category)?.label} data-component="InterestPicker">
            {categoryInterests(category).map((key) => option(key))}
          </ul>
        </>
      )}
      {gathering && !trimmed && <button type="button" className="button outline ip-browse-toggle"
        aria-expanded={expanded} onClick={() => setExpanded(!expanded)}>
        {t(expanded ? "common.showLess" : "interests.showAll")}
      </button>}
    </div>
  );
}
