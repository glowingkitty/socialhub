/**
 * Settings → Connected accounts → Buffer (docs/specs/crossposting.md): paste a personal Buffer
 * API key, check it, see the Buffer channels it can post to, choose the default channels and
 * "post now" or "add to queue", refresh or disconnect. It says plainly what SocialHub sends to
 * Buffer and when. The key goes into the shared core (end-to-end encrypted settings) and is
 * never shown again, only its last four characters.
 * Native: BufferSettingsView.swift.
 */
import { useEffect, useId, useRef, useState } from "react";
import { useStore } from "#lib/store";
import {
  BUFFER_KEY_URL, bufferError, cleanKey, keyProblem, bufferState, channelName, crosspostApi, serviceName, usable,
  isDirect, type CrosspostProvider, type BufferChannel, type BufferView, type CrosspostBackend, type CrosspostMode,
} from "#lib/crosspost";
import "./BufferSettings.css";

export interface BufferSettingsProps {
  /** The core's Buffer operations; absent when this build or visitor can't use Buffer. */
  api?: CrosspostBackend;
  /** Signed in with an account (guests and the demo can't connect Buffer). */
  account: boolean;
  /** A connection to show at once (previews); otherwise loaded from `api`. */
  initial?: BufferView;
}

/** A small original badge per service (no platform logos). */
export function ServiceBadge({ service }: { service: string }) {
  const name = serviceName(service);
  return <span className="service-badge" data-service={service} aria-hidden="true">{name === "X" ? "X" : name.slice(0, 1)}</span>;
}

export function BufferNotice() {
  return (
    <p className="note buffer-notice" data-buffer-notice>
      When you choose Buffer channels for a <strong>public</strong> post, SocialHub sends the post’s text and its
      photos or video (full quality, without metadata such as location) to Buffer, which publishes them on the
      platforms you chose under their own rules. Met and close-friends posts are never sent. Your keys are stored
      end-to-end encrypted with your settings; SocialHub’s server passes the matching key to Buffer for each request and never
      stores it.
    </p>
  );
}

export default function BufferSettings({ api = crosspostApi(), account, initial }: BufferSettingsProps) {
  useStore();
  const id = useId();
  const [view, setView] = useState<BufferView | null>(initial ?? bufferState.view);
  const [key, setKey] = useState("");
  const [busy, setBusy] = useState<"" | "connect" | "refresh" | "save" | "disconnect">("");
  const [status, setStatus] = useState("");
  const [error, setError] = useState("");
  const [confirm, setConfirm] = useState<string | null>(null);
  const [adding, setAdding] = useState<CrosspostProvider | null>(null);
  const [target, setTarget] = useState("");
  const provider = adding ?? "buffer";
  const providerName = serviceName(provider);
  const keyInput = useRef<HTMLInputElement>(null);

  /** A pasted key, cleaned (whitespace, quotes) and checked at once. */
  function fill(text: string) {
    const clean = cleanKey(text);
    setKey(clean);
    setStatus("");
    setError(provider === "buffer" ? keyProblem(clean) : "");
  }

  /** "Paste from clipboard": one tap where the browser allows reading it, otherwise the field. */
  async function pasteKey() {
    try {
      const text = await navigator.clipboard?.readText?.();
      if (text?.trim()) { fill(text); return; }
      setStatus("The clipboard is empty. Copy the key in Buffer first.");
    } catch {
      setStatus("This browser didn’t let SocialHub read the clipboard. Paste into the field instead (long-press, or Ctrl+V / ⌘V).");
    }
    keyInput.current?.focus();
  }

  useEffect(() => {
    if (initial || !api || !account) return;
    let active = true;
    api.get().then((next) => {
      if (!active) return;
      setView(next);
      bufferState.view = next;
    }, (e) => active && setError(bufferError(e, "Couldn’t load your Buffer connection.")));
    return () => { active = false; };
  }, [api, account]);

  function apply(next: BufferView) {
    setView(next);
    if (!initial) bufferState.view = next;
  }
  async function run(kind: typeof busy, action: () => Promise<BufferView>, done: string): Promise<boolean> {
    setBusy(kind);
    setError("");
    setStatus("");
    try {
      apply(await action());
      setStatus(done);
      return true;
    } catch (e) {
      setError(bufferError(e));
      return false;
    } finally {
      setBusy("");
    }
  }

  if (!api || !account) {
    return (
      <section className="buffer-settings" aria-labelledby={id + "-title"} data-component="BufferSettings" data-state="unavailable">
        <h3 id={id + "-title"}>Cross-posting</h3>
        <p className="note">Cross-post your public posts to Instagram, Mastodon, Bluesky, LinkedIn, X, Threads and Facebook through your own Buffer account.</p>
        <p className="note" role="status">{api ? "Buffer needs a SocialHub account. Log in or create one first." : "Not available in this demo: public posts and Buffer need a SocialHub account."}</p>
      </section>
    );
  }

  function startConnection(provider: CrosspostProvider | null) {
    setAdding(provider);
    setKey("");
    setTarget("");
    setError("");
  }

  const connectionForm = (
      <>
        {provider === "buffer" ? <ol className="buffer-steps">
          <li>In Buffer, open <a href={BUFFER_KEY_URL} target="_blank" rel="noreferrer noopener">Settings → API</a> and create a new key.</li>
          <li>Give it the permissions for posts, assets (media) and account.</li>
          <li>Paste the key here. Buffer shows it only once.</li>
        </ol> : <p className="note">{provider === "discord"
          ? "Create an incoming webhook for a Discord channel you manage and paste its URL."
          : "Add your Telegram bot to a channel as an administrator with permission to post messages, then enter its token and channel."}
          {" "}Public posts you choose are sent directly to that channel. SocialHub stores the credential with your encrypted settings and forwards it only to that service when needed.</p>}
        <form className="buffer-connect" onSubmit={(event) => {
          event.preventDefault();
          const clean = cleanKey(key);
          if (!clean || busy) return;
          const problem = provider === "buffer" ? keyProblem(clean) : "";
          if (problem) { setError(problem); return; }
          void run("connect", () => api.connect(clean, provider, target.trim()), `${providerName} connected.`)
            .then((ok) => { if (ok) startConnection(null); });
        }}>
          <label htmlFor={id + "-key"}>{provider === "discord" ? "Discord webhook URL" : provider === "telegram" ? "Telegram bot token" : "Buffer API key"}</label>
          <input id={id + "-key"} ref={keyInput} type="password" autoComplete="off" spellCheck={false} value={key} disabled={!!busy}
            aria-invalid={!!error || undefined} aria-describedby={error ? id + "-error" : undefined}
            onChange={(event) => { setKey(event.currentTarget.value); setError(""); setStatus(""); }}
            onPaste={(event) => {
              const text = event.clipboardData?.getData("text");
              if (!text) return;
              event.preventDefault();
              fill(text);
            }} placeholder={provider === "discord" ? "Paste the webhook URL" : "Paste your key"} />
          {provider === "telegram" ? <>
            <label htmlFor={id + "-target"}>Telegram channel</label>
            <input id={id + "-target"} placeholder="@channel or channel ID" value={target} disabled={!!busy}
              autoComplete="off" spellCheck={false} onChange={(event) => setTarget(event.currentTarget.value)} />
          </> : null}
          <button type="button" className="button outline buffer-paste" disabled={!!busy} onClick={() => void pasteKey()}>Paste from clipboard</button>
          <button type="submit" className="button primary" disabled={!cleanKey(key) || (provider === "telegram" && !target.trim()) || !!busy}>{busy === "connect" ? "Checking…" : "Connect"}</button>
        </form>
      </>
  );
  const directActions = (
    <div className="buffer-actions">
      <button type="button" className="button outline" disabled={!!busy || (view?.accounts?.length ?? 0) >= 5} onClick={() => startConnection("discord")}>Connect Discord channel</button>
      <button type="button" className="button outline" disabled={!!busy || (view?.accounts?.length ?? 0) >= 5} onClick={() => startConnection("telegram")}>Connect Telegram channel</button>
    </div>
  );
  const cancel = (
    <button type="button" className="button outline" disabled={!!busy} onClick={() => startConnection(null)}>Cancel adding account</button>
  );
  if (!view?.connected) {
    return (
      <section className="buffer-settings" aria-labelledby={id + "-title"} data-component="BufferSettings" data-state="disconnected">
        <h3 id={id + "-title"}>Cross-posting</h3>
        {provider === "buffer" ? <BufferNotice /> : null}
        {connectionForm}
        {adding ? cancel : directActions}
        {status ? <p className="note" role="status">{status}</p> : null}
        {error ? <p id={id + "-error"} className="buffer-error" role="alert">{error}</p> : null}
      </section>
    );
  }

  const accounts = view.accounts ?? [{ id: "", key_hint: view.key_hint ?? "", provider: "buffer" as const }];
  const channels = view.channels ?? [];
  const defaults = view.defaults ?? [];
  const mode: CrosspostMode = view.mode ?? "now";
  const choosable = channels.filter(usable);
  const other = channels.filter((channel) => !usable(channel));

  /** Show the choice at once; go back if it couldn't be saved. */
  function save(choice: { defaults?: string[]; mode?: CrosspostMode }) {
    const before = view!;
    apply({ ...before, ...choice });
    void run("save", () => api!.choose(choice), "Saved.").then((ok) => { if (!ok) apply(before); });
  }
  function toggle(channel: BufferChannel, on: boolean) {
    save({ defaults: on ? [...defaults, channel.id].slice(0, 10) : defaults.filter((d) => d !== channel.id) });
  }

  return (
    <section className="buffer-settings" aria-labelledby={id + "-title"} data-component="BufferSettings" data-state="connected">
      <h3 id={id + "-title"}>Cross-posting</h3>
      <BufferNotice />
      {accounts.map((account) => {
        const direct = account.provider && isDirect(account.provider);
        const label = serviceName(account.provider ?? "buffer");
        return (
        <div key={account.id} className="buffer-account">
          <p className="buffer-connected" data-buffer-connected>
            <span className="buffer-dot" aria-hidden="true" />{direct ? label : "Connected"} <span className="note">· {direct ? account.name || "Channel" : `key ending ${account.key_hint}`}</span>
          </p>
          <div className="buffer-actions">
            <button type="button" className="button outline" disabled={!!busy} onClick={() => void run("refresh", () => api.refresh(account.id || undefined), "Channels updated.")}>
              {busy === "refresh" ? "Refreshing…" : "Refresh channels"}
            </button>
            {confirm === account.id ? <>
              <button type="button" className="button danger" disabled={!!busy} onClick={() => void run("disconnect", () => api.disconnect(account.id || undefined), direct ? `${label} disconnected.` : "Buffer account disconnected.").then(() => setConfirm(null))}>
                Disconnect {label}</button>
              <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm(null)}>Cancel</button>
            </> : <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm(account.id)}>Disconnect…</button>}
          </div>
          {confirm === account.id ? <p className="note" role="note">Disconnecting removes the key from all your devices. Posts already sent stay on the other platforms.</p> : null}
        </div>
        );
      })}
      {adding ? <>
        {connectionForm}
        {cancel}
      </> : <>
        <button type="button" className="button outline" disabled={!!busy || accounts.length >= 5} onClick={() => startConnection("buffer")}>
          {accounts.some((account) => !account.provider || account.provider === "buffer") ? "Add another Buffer account" : "Connect Buffer account"}
        </button>
        {directActions}
      </>}
      <fieldset className="buffer-channels" disabled={!!busy}>
        <legend>Default channels</legend>
        <p className="note">Chosen for every new public post. The composer remembers your last choice here.</p>
        {choosable.length ? <ul>
          {choosable.map((channel) => (
            <li key={channel.id}>
              <label className="buffer-channel">
                <input type="checkbox" checked={defaults.includes(channel.id)} onChange={(event) => toggle(channel, event.currentTarget.checked)} />
                <ServiceBadge service={channel.service} />
                <span className="buffer-channel-name">{channelName(channel)}<small>{serviceName(channel.service)}{channel.account_hint ? ` · Buffer key ending ${channel.account_hint}` : ""}{channel.notification_only ? " · reminder in the Buffer app" : ""}{channel.paused ? " · queue paused" : ""}</small></span>
              </label>
            </li>
          ))}
        </ul> : <p className="note" role="status">No channels SocialHub can post to yet. Connect Instagram, Mastodon, Bluesky, LinkedIn, X, Threads or Facebook in Buffer, then refresh.</p>}
        {other.length ? <ul className="buffer-other" aria-label="Channels SocialHub can’t post to">
          {other.map((channel) => (
            <li key={channel.id}>
              <span className="buffer-channel" aria-disabled="true">
                <ServiceBadge service={channel.service} />
                <span className="buffer-channel-name">{channelName(channel)}<small>{serviceName(channel.service)}{channel.account_hint ? ` · Buffer key ending ${channel.account_hint}` : ""} · {!channel.supported ? "not supported yet" : channel.disconnected ? "disconnected in Buffer" : "locked in Buffer"}</small></span>
              </span>
            </li>
          ))}
        </ul> : null}
      </fieldset>
      <fieldset className="buffer-mode" disabled={busy === "refresh" || busy === "disconnect"}>
        <legend>{channels.some((channel) => isDirect(channel.service)) ? "Cross-post delivery" : "Send to Buffer"}</legend>
        {channels.some((channel) => isDirect(channel.service)) ? <p className="note">Discord and Telegram are available with Post immediately.</p> : null}
        {([["now", "Post immediately"], ["queue", "Add to Buffer queue"]] as const).map(([value, label]) => (
          <label key={value} className="buffer-radio">
            <input type="radio" name={id + "-mode"} value={value} checked={mode === value}
              onChange={() => save({ mode: value })} />
            <span>{label}</span>
          </label>
        ))}
      </fieldset>
      {error ? <p id={id + "-error"} className="buffer-error" role="alert">{error}</p> : null}
      <p className="status" role="status">{status}</p>
    </section>
  );
}
