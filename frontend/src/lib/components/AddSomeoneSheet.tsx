import { useEffect, useRef, useState, type FormEvent } from "react";
import { openAddContact } from "#lib/add-handoff";
import { backend, REAL_BACKEND } from "#lib/backend";
import { classifyContactInput } from "#lib/contact-input";
import { platformInfo, typedAccount, type TypedPlatform } from "#lib/contact-links";
import { demo } from "#lib/demo";
import { t } from "#lib/i18n";
import { avatarSrc } from "#lib/media";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import type { Person } from "#lib/types";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import { formPlatforms } from "./ContactForm";
import Lucide from "./Lucide";
import PlatformIcon, { linkText } from "./PlatformIcon";
import "./AddSomeoneSheet.css";

interface Props {
  onClose: () => void;
  /** Whether this account may look people up by username; guests and some accounts may not. */
  canSearch?: boolean;
}

const plain = (text: string) => text.trim().replace(/^@/, "").toLowerCase();

/**
 * Add someone without scanning (docs/ui/refined, `PhAddNo`): by SocialHub username (or a pasted
 * link, or another app's username or number, as the add-contact field takes them), by importing
 * contacts, or by hand. Each way goes on in the add-contact page.
 */
export default function AddSomeoneSheet({ onClose, canSearch = !REAL_BACKEND || (backend().canSearchPeople?.() ?? false) }: Props) {
  const [query, setQuery] = useState("");
  const [found, setFound] = useState<Person[]>([]);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const latest = useRef(query);
  latest.current = query;
  const input = classifyContactInput(query, REAL_BACKEND ? [] : demo.people, window.location.origin);
  const people = REAL_BACKEND ? found : "matches" in input ? input.matches : [];
  const search = async (text: string) => (/^[a-z0-9_]{2,40}$/.test(plain(text)) ? (await backend().searchPeople?.(plain(text))) ?? [] : []);

  useEffect(() => {
    if (!REAL_BACKEND || !canSearch) return;
    let active = true;
    const timer = setTimeout(() => void search(query).then((result) => { if (active) setFound(result); }, () => { if (active) setFound([]); }), 250);
    return () => { active = false; clearTimeout(timer); };
  }, [canSearch, query]);

  function choose(platform: TypedPlatform) {
    const parsed = typedAccount(platform, query);
    if ("error" in parsed) setError(linkText(parsed.error));
    else openAddContact({ kind: "account", parsed, via: "typed" });
  }
  async function submit(event: FormEvent) {
    event.preventDefault();
    if (input.kind === "empty" || busy) return;
    if (input.kind === "link") return openAddContact({ kind: "account", parsed: input.parsed, via: "paste" });
    if (input.kind === "socialhub-link") return openAddContact({ kind: "person", person: input.person });
    let matches = people;
    if (REAL_BACKEND) {
      setBusy(true);
      matches = await search(query).catch(() => []);
      setBusy(false);
      if (latest.current !== query) return;
      setFound(matches);
    }
    const exact = matches.find((person) => plain(person.handle) === plain(query));
    if (exact) openAddContact({ kind: "person", person: exact });
    else if (!matches.length) setError(t(input.kind === "text" ? "addContact.noOneWithUsername" : "addContact.chooseAppError"));
  }

  return <BottomSheet className="add-someone" heading={t("addContact.addSomeone")} tint="var(--share-tint)" picture={<div className="add-someone-top" />} onClose={onClose}>
    <div className="add-someone-ways">
      {canSearch ? <button type="button" aria-pressed="true" onClick={() => document.getElementById("add-someone-username")?.focus()}><Lucide name="at-sign" size={28} />{t("onboarding.username")}</button> : null}
      <button type="button" onClick={() => void goto(sectionHref("add_contact", { preservePanel: false, query: { import: "contacts" } }))}><Lucide name="book-user" size={28} />{t("onboarding.contacts")}</button>
      <button type="button" onClick={() => openAddContact({ kind: "form" })}><Lucide name="pencil" size={27} />{t("addContact.byHand")}</button>
    </div>
    {canSearch ? <form onSubmit={(event) => void submit(event)} noValidate>
      <label className="add-someone-field">
        <Lucide name="at-sign" size={21} />
        <input id="add-someone-username" aria-label={t("addContact.searchUsername")} placeholder={t("onboarding.username")} value={query}
          autoComplete="off" autoCapitalize="none" autoCorrect="off" spellCheck={false} enterKeyHint="go" aria-invalid={!!error}
          onChange={(event) => { setQuery(event.currentTarget.value); setFound([]); setError(""); }} />
      </label>
      <div className="add-someone-results" aria-live="polite">
        {people.map((person) => <button key={person.id} type="button" onClick={() => openAddContact({ kind: "person", person })}>
          <img src={avatarSrc(person)} alt="" /><span><strong>{person.name}</strong><small>@{plain(person.handle)}</small></span>
        </button>)}
        {input.kind === "handle" || input.kind === "phone" ? <div className="add-someone-apps" role="group" aria-label={t("addContact.a11yWhichApp")}>
          {formPlatforms.map((platform) => <button key={platform} type="button" aria-label={platformInfo[platform].name} title={platformInfo[platform].name} onClick={() => choose(platform)}><PlatformIcon platform={platform} size={44} /></button>)}
        </div> : null}
        {error ? <p role="alert">{error}</p> : null}
      </div>
      <MainButton type="submit" icon="user-plus" label={t("common.add")} disabled={busy} />
    </form> : null}
  </BottomSheet>;
}
