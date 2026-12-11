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
import { t, tRich } from "#lib/i18n";
import {
  BUFFER_KEY_URL, bufferError, cleanKey, keyProblem, bufferState, channelName, crosspostApi, serviceName, usable,
  type BufferChannel, type BufferView, type CrosspostBackend, type CrosspostMode,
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
  return <span className="service-badge" data-service={service} aria-hidden="true">{name.slice(0, 1)}</span>;
}

export function BufferNotice() {
  return (
    <p className="note buffer-notice" data-buffer-notice>
      {tRich("crosspost.notice", { strong: (chunks) => <strong>{chunks}</strong> })}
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
  const [confirm, setConfirm] = useState(false);
  const keyInput = useRef<HTMLInputElement>(null);

  /** A pasted key, cleaned (whitespace, quotes) and checked at once. */
  function fill(text: string) {
    const clean = cleanKey(text);
    setKey(clean);
    setStatus("");
    setError(keyProblem(clean));
  }

  /** "Paste from clipboard": one tap where the browser allows reading it, otherwise the field. */
  async function pasteKey() {
    try {
      const text = await navigator.clipboard?.readText?.();
      if (text?.trim()) { fill(text); return; }
      setStatus(t("crosspost.clipboardEmpty"));
    } catch {
      setStatus(t("crosspost.clipboardDenied"));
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
    }, (e) => active && setError(bufferError(e, t("crosspost.loadError"))));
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
        <h3 id={id + "-title"}>{t("crosspost.title")}</h3>
        <p className="note">{t("crosspost.unavailableIntro")}</p>
        <p className="note" role="status">{t(api ? "crosspost.needsAccount" : "crosspost.notInDemo")}</p>
      </section>
    );
  }

  if (!view?.connected) {
    const working = busy === "connect";
    return (
      <section className="buffer-settings" aria-labelledby={id + "-title"} data-component="BufferSettings" data-state="disconnected">
        <h3 id={id + "-title"}>{t("crosspost.title")}</h3>
        <p className="note">{t("crosspost.intro")}</p>
        <ol className="buffer-steps">
          <li>{tRich("crosspost.step1", { link: (chunks) => <a href={BUFFER_KEY_URL} target="_blank" rel="noreferrer noopener">{chunks}</a> })}</li>
          <li>{t("crosspost.step2")}</li>
          <li>{t("crosspost.step3")}</li>
        </ol>
        <BufferNotice />
        <form className="buffer-connect" onSubmit={(event) => {
          event.preventDefault();
          const clean = cleanKey(key);
          if (!clean || working) return;
          const problem = keyProblem(clean);
          if (problem) { setError(problem); return; }
          void run("connect", () => api.connect(clean), t("crosspost.connected")).then((ok) => { if (ok) setKey(""); });
        }}>
          <label htmlFor={id + "-key"}>{t("crosspost.keyLabel")}</label>
          <input id={id + "-key"} ref={keyInput} type="password" autoComplete="off" spellCheck={false} value={key} disabled={working}
            aria-invalid={!!error || undefined} aria-describedby={error ? id + "-error" : undefined}
            onChange={(event) => { setKey(event.currentTarget.value); setError(""); setStatus(""); }}
            onPaste={(event) => {
              const text = event.clipboardData?.getData("text");
              if (!text) return;
              event.preventDefault();
              fill(text);
            }} placeholder={t("crosspost.keyPlaceholder")} />
          <button type="button" className="button outline buffer-paste" disabled={working} onClick={() => void pasteKey()}>{t("crosspost.pasteFromClipboard")}</button>
          <button type="submit" className="button primary" disabled={!cleanKey(key) || working}>{t(working ? "crosspost.checking" : "crosspost.connect")}</button>
        </form>
        {status ? <p className="note" role="status">{status}</p> : null}
        {error ? <p id={id + "-error"} className="buffer-error" role="alert">{error}</p> : null}
      </section>
    );
  }

  const channels = view.channels ?? [];
  const defaults = view.defaults ?? [];
  const mode: CrosspostMode = view.mode ?? "now";
  const choosable = channels.filter(usable);
  const other = channels.filter((channel) => !usable(channel));

  /** Show the choice at once; go back if it couldn't be saved. */
  function save(choice: { defaults?: string[]; mode?: CrosspostMode }) {
    const before = view!;
    apply({ ...before, ...choice });
    void run("save", () => api!.choose(choice), t("crosspost.saved")).then((ok) => { if (!ok) apply(before); });
  }
  function toggle(channel: BufferChannel, on: boolean) {
    save({ defaults: on ? [...defaults, channel.id].slice(0, 10) : defaults.filter((d) => d !== channel.id) });
  }

  return (
    <section className="buffer-settings" aria-labelledby={id + "-title"} data-component="BufferSettings" data-state="connected">
      <h3 id={id + "-title"}>{t("crosspost.title")}</h3>
      <p className="buffer-connected" data-buffer-connected>
        <span className="buffer-dot" aria-hidden="true" />{t("crosspost.connectedLabel")} <span className="note">{t("crosspost.keyEnding", { hint: view.key_hint ?? "" })}</span>
      </p>
      <BufferNotice />
      <fieldset className="buffer-channels" disabled={busy === "refresh" || busy === "disconnect"}>
        <legend>{t("crosspost.defaultChannels")}</legend>
        <p className="note">{t("crosspost.defaultsHint")}</p>
        {choosable.length ? <ul>
          {choosable.map((channel) => (
            <li key={channel.id}>
              <label className="buffer-channel">
                <input type="checkbox" checked={defaults.includes(channel.id)} onChange={(event) => toggle(channel, event.currentTarget.checked)} />
                <ServiceBadge service={channel.service} />
                <span className="buffer-channel-name">{channelName(channel)}<small>{serviceName(channel.service)}{channel.notification_only ? <>{" · "}{t("crosspost.detailReminder")}</> : null}{channel.paused ? <>{" · "}{t("crosspost.detailPaused")}</> : null}</small></span>
              </label>
            </li>
          ))}
        </ul> : <p className="note" role="status">{t("crosspost.noChannels")}</p>}
        {other.length ? <ul className="buffer-other" aria-label={t("crosspost.a11yUnsupportedChannels")}>
          {other.map((channel) => (
            <li key={channel.id}>
              <span className="buffer-channel" aria-disabled="true">
                <ServiceBadge service={channel.service} />
                <span className="buffer-channel-name">{channelName(channel)}<small>{serviceName(channel.service)} · {t(!channel.supported ? "crosspost.detailUnsupported" : channel.disconnected ? "crosspost.detailDisconnected" : "crosspost.detailLocked")}</small></span>
              </span>
            </li>
          ))}
        </ul> : null}
      </fieldset>
      <fieldset className="buffer-mode" disabled={busy === "refresh" || busy === "disconnect"}>
        <legend>{t("crosspost.sendTo")}</legend>
        {([["now", "crosspost.modeNow"], ["queue", "crosspost.modeQueue"]] as const).map(([value, label]) => (
          <label key={value} className="buffer-radio">
            <input type="radio" name={id + "-mode"} value={value} checked={mode === value}
              onChange={() => save({ mode: value })} />
            <span>{t(label)}</span>
          </label>
        ))}
      </fieldset>
      <div className="buffer-actions">
        <button type="button" className="button outline" disabled={!!busy} onClick={() => void run("refresh", () => api.refresh(), t("crosspost.channelsUpdated"))}>
          {t(busy === "refresh" ? "crosspost.refreshing" : "crosspost.refreshChannels")}
        </button>
        {confirm ? <>
          <button type="button" className="button danger" disabled={!!busy} onClick={() => void run("disconnect", () => api.disconnect(), t("crosspost.disconnected")).then(() => setConfirm(false))}>
            {t("crosspost.disconnectBuffer")}</button>
          <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm(false)}>{t("common.cancel")}</button>
        </> : <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm(true)}>{t("crosspost.disconnectEllipsis")}</button>}
      </div>
      {confirm ? <p className="note" role="note">{t("crosspost.disconnectNote")}</p> : null}
      {error ? <p className="buffer-error" role="alert">{error}</p> : null}
      <p className="status" role="status">{status}</p>
    </section>
  );
}
