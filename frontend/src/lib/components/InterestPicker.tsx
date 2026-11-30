import { useId, useState } from "react";
import {
  addInterest, categoryInterests, curatedFor, customKey, customText, interestCategories, interestLabel, isCustom,
  matchKey, MAX_CUSTOM_TAGS, MAX_GATHERING_INTERESTS, MAX_INTERESTS, normalizeTag, searchInterests, tagProblem,
  type OwnInterest,
} from "#lib/interests";
import { friendlyError } from "#lib/backend/errors";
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
}

/**
 * Pick interests: search the curated list (labels and synonyms: "bouldering" finds Climbing),
 * browse by category, choose public or private for each one, and add up to five of your own
 * tags, each checked against the community guidelines before it is added.
 */
export default function InterestPicker({ value, onChange, mode = "profile", allowPublic = true, checkTag, initialQuery = "", initialCategory }: Props) {
  const id = useId();
  const gathering = mode === "gathering";
  const categories = interestCategories();
  const [query, setQuery] = useState(initialQuery);
  const [category, setCategory] = useState(initialCategory ?? categories[0]?.id ?? "");
  const [busy, setBusy] = useState("");
  const [message, setMessage] = useState<{ text: string; alert: boolean } | null>(null);
  const curatedCount = value.filter((item) => !isCustom(item.key)).length;
  const customCount = value.length - curatedCount;
  const limit = gathering ? MAX_GATHERING_INTERESTS : MAX_INTERESTS;
  const selected = new Set(value.map((item) => matchKey(item.key)));
  const defaultVisibility: OwnInterest["visibility"] = gathering || allowPublic ? "public" : "private";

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
      setMessage({ text: `You can add up to ${limit} interests.`, alert: true });
      return;
    }
    const next = addInterest(value, key, defaultVisibility);
    if (next.problem) setMessage({ text: next.problem, alert: true });
    else {
      onChange(next.list);
      setMessage({ text: `${interestLabel(key)} added.`, alert: false });
    }
  }

  async function addCustom() {
    const problem = tagProblem(trimmed);
    if (problem) return setMessage({ text: problem, alert: true });
    if (customCount >= MAX_CUSTOM_TAGS) return setMessage({ text: `You can add up to ${MAX_CUSTOM_TAGS} of your own tags.`, alert: true });
    // Your own tags start private: only people you've met see them until you make one public.
    const visibility: OwnInterest["visibility"] = "private";
    setBusy(trimmed);
    setMessage({ text: "Checking your tag…", alert: false });
    try {
      const result = await checkTag!(trimmed, visibility);
      if (!result.ok) return setMessage({ text: result.reason, alert: true });
      const key = result.curated ? result.curated : customKey(result.tag ?? trimmed);
      const next = addInterest(value, key, result.curated ? defaultVisibility : visibility);
      if (next.problem) return setMessage({ text: next.problem, alert: true });
      onChange(next.list);
      setQuery("");
      setMessage({ text: `${interestLabel(key)} added${result.curated ? "" : " as your own tag"}.`, alert: false });
    } catch (error) {
      setMessage({ text: friendlyError(error, "Your tag couldn’t be checked. Try again."), alert: true });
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
        return setMessage({ text: friendlyError(error, "Your tag couldn’t be checked. Try again."), alert: true });
      } finally {
        setBusy("");
      }
    }
    onChange(value.map((entry) => (entry.key === item.key ? { ...entry, visibility } : entry)));
    setMessage({ text: `${interestLabel(item.key)} is now ${visibility === "public" ? "public" : "private: only people you’ve met see it"}.`, alert: false });
  }

  const option = (key: string, via?: string) => {
    const on = selected.has(matchKey(key));
    return (
      <li key={key}>
        <button type="button" className="ip-option" aria-pressed={on} onClick={() => toggle(key)} data-interest={key} data-component="InterestPicker">
          <span>{interestLabel(key)}</span>
          {via ? <small>matches “{via}”</small> : null}
        </button>
      </li>
    );
  };

  return (
    <div className={["interest-picker", gathering ? "gathering" : ""].filter(Boolean).join(" ")} data-component="InterestPicker">
      <p className="ip-count" data-component="InterestPicker">
        {gathering ? `${value.length} of ${limit} interests`
          : `${curatedCount} of ${MAX_INTERESTS} interests · ${customCount} of ${MAX_CUSTOM_TAGS} own tags`}
      </p>
      {value.length ? (
        <ul className="ip-selected" aria-label={gathering ? "Chosen interests" : "Your interests"} data-component="InterestPicker">
          {value.map((item) => {
            const label = interestLabel(item.key);
            const isPublic = item.visibility === "public";
            return (
              <li key={item.key} className="ip-item" data-interest={item.key} data-visibility={gathering ? undefined : item.visibility} data-component="InterestPicker">
                <span className="ip-item-label">{label}{isCustom(item.key) ? <small> · your tag</small> : null}</span>
                {gathering ? null : (
                  <button type="button" className="ip-visibility" disabled={!!busy || (!isPublic && !allowPublic)}
                    aria-label={`${label}: ${isPublic ? "public" : "private"}. Make it ${isPublic ? "private" : "public"}`}
                    title={!allowPublic ? "Public interests need an account" : undefined}
                    onClick={() => void setVisibility(item, isPublic ? "private" : "public")} data-component="InterestPicker">
                    {isPublic ? <GlobeGlyph /> : <LockGlyph />}
                    <span>{busy === item.key ? "Checking…" : isPublic ? "Public" : "Private"}</span>
                  </button>
                )}
                <button type="button" className="ip-remove" aria-label={`Remove ${label}`} disabled={!!busy}
                  onClick={() => { onChange(value.filter((entry) => entry.key !== item.key)); setMessage({ text: `${label} removed.`, alert: false }); }}
                  data-component="InterestPicker">×</button>
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="ip-empty" data-component="InterestPicker">{gathering ? "No interests yet." : "No interests yet. Pick a few so people can find what you have in common."}</p>
      )}
      {gathering ? null : (
        <p className="ip-legend" data-component="InterestPicker">
          <span><GlobeGlyph /> Public: on your public profile, for everyone.</span>
          <span><LockGlyph /> Private: end-to-end encrypted, only for people you’ve met.</span>
        </p>
      )}
      <label className="ip-search" data-component="InterestPicker">
        <span>Search interests</span>
        <input type="search" value={query} maxLength={60} placeholder={gathering ? "Search, e.g. cycling" : "Search, e.g. bouldering"}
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
          <ul className="ip-options" aria-label={`Interests matching “${trimmed}”`} data-component="InterestPicker">
            {results.map(({ id: key, via }) => option(key, via))}
          </ul>
          {!results.length && !canAddCustom ? <p className="ip-empty" data-component="InterestPicker">No interest matches “{trimmed}”.</p> : null}
          {canAddCustom ? (
            <button type="button" className="button outline ip-add-custom" disabled={!!busy || customCount >= MAX_CUSTOM_TAGS} onClick={() => void addCustom()} data-component="InterestPicker">
              {busy === trimmed ? "Checking…" : `Add “${trimmed}” as your own tag`}
            </button>
          ) : null}
          {canAddCustom ? (
            <p className="ip-hint" data-component="InterestPicker">
              {customCount >= MAX_CUSTOM_TAGS ? `You already have ${MAX_CUSTOM_TAGS} own tags. Remove one to add another.`
                : "Your own tags are checked against the community guidelines before they’re added, and start private."}
            </p>
          ) : null}
        </>
      ) : (
        <>
          <div className="ip-categories" role="group" aria-label="Interest categories" data-component="InterestPicker">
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
    </div>
  );
}
