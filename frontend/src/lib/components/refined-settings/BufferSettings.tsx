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
  isDirect, type CrosspostProvider, type BufferChannel, type BufferView, type CrosspostBackend, type CrosspostMode,
} from "#lib/crosspost";
import "../BufferSettings.css";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsChoiceRows, SettingsNotice, SettingsSection, SettingsSwitchRow } from "../SettingsRow";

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

  /** t("crosspost.pasteFromClipboard"): one tap where the browser allows reading it, otherwise the field. */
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
      <div className="buffer-settings" data-component="BufferSettings" data-state="unavailable">
        <SettingsSection icon="link" title={t("crosspost.title")} more={[{ label: t("crosspost.title"), text: t("crosspost.unavailableIntro") }]}>
          <SettingsNotice><span role="status">{t(api ? "crosspost.needsAccount" : "crosspost.notInDemo")}</span></SettingsNotice>
        </SettingsSection>
      </div>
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
          <li>{tRich("crosspost.step1", { link: (chunks) => <a href={BUFFER_KEY_URL} target="_blank" rel="noreferrer noopener">{chunks}</a> })}</li>
          <li>{t("crosspost.step2")}</li>
          <li>{t("crosspost.step3")}</li>
        </ol> : <p className="note">{provider === "discord"
          ? t("crosspost.discordSetup")
          : t("crosspost.telegramSetup")}
          {" "}{t("crosspost.directNotice")}</p>}
        <form className="buffer-connect" onSubmit={(event) => {
          event.preventDefault();
          const clean = cleanKey(key);
          if (!clean || busy) return;
          const problem = provider === "buffer" ? keyProblem(clean) : "";
          if (problem) { setError(problem); return; }
          void run("connect", () => api.connect(clean, provider, target.trim()), t("crosspost.connectedProvider", { provider: providerName }))
            .then((ok) => { if (ok) startConnection(null); });
        }}>
          <label htmlFor={id + "-key"}>{provider === "discord" ? t("crosspost.discordUrl") : provider === "telegram" ? t("crosspost.telegramToken") : t("crosspost.keyLabel")}</label>
          <input id={id + "-key"} ref={keyInput} type="password" autoComplete="off" spellCheck={false} value={key} disabled={!!busy}
            aria-invalid={!!error || undefined} aria-describedby={error ? id + "-error" : undefined}
            onChange={(event) => { setKey(event.currentTarget.value); setError(""); setStatus(""); }}
            onPaste={(event) => {
              const text = event.clipboardData?.getData("text");
              if (!text) return;
              event.preventDefault();
              fill(text);
            }} placeholder={provider === "discord" ? t("crosspost.pasteWebhook") : t("crosspost.keyPlaceholder")} />
          {provider === "telegram" ? <>
            <label htmlFor={id + "-target"}>{t("crosspost.telegramChannel")}</label>
            <input id={id + "-target"} placeholder={t("crosspost.telegramChannelHint")} value={target} disabled={!!busy}
              autoComplete="off" spellCheck={false} onChange={(event) => setTarget(event.currentTarget.value)} />
          </> : null}
          <button type="button" className="button outline buffer-paste" disabled={!!busy} onClick={() => void pasteKey()}>{t("crosspost.pasteFromClipboard")}</button>
          <button type="submit" className="button primary" disabled={!cleanKey(key) || (provider === "telegram" && !target.trim()) || !!busy}>{busy === "connect" ? t("crosspost.checking") : t("crosspost.connect")}</button>
        </form>
    </>
  );
  const directActions = (
    <div className="buffer-actions">
      <button type="button" className="button outline" disabled={!!busy || (view?.accounts?.length ?? 0) >= 5} onClick={() => startConnection("discord")}>{t("crosspost.connectDiscord")}</button>
      <button type="button" className="button outline" disabled={!!busy || (view?.accounts?.length ?? 0) >= 5} onClick={() => startConnection("telegram")}>{t("crosspost.connectTelegram")}</button>
    </div>
  );
  const cancel = (
    <button type="button" className="button outline" disabled={!!busy} onClick={() => startConnection(null)}>{t("crosspost.cancelAdding")}</button>
  );
  if (!view?.connected) {
    return (
      <section className="buffer-settings" aria-labelledby={id + "-title"} data-component="BufferSettings" data-state="disconnected">
        <h3 id={id + "-title"}>{t("crosspost.title")}</h3>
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
    void run("save", () => api!.choose(choice), t("crosspost.saved")).then((ok) => { if (!ok) apply(before); });
  }
  function toggle(channel: BufferChannel, on: boolean) {
    save({ defaults: on ? [...defaults, channel.id].slice(0, 10) : defaults.filter((d) => d !== channel.id) });
  }

  return (
    <section className="buffer-settings" aria-labelledby={id + "-title"} data-component="BufferSettings" data-state="connected">
      <h3 id={id + "-title"}>{t("crosspost.title")}</h3>
      <BufferNotice />
      {accounts.map((account) => {
        const direct = account.provider && isDirect(account.provider);
        const label = serviceName(account.provider ?? "buffer");
        return (
        <div key={account.id} className="buffer-account">
          <p className="buffer-connected" data-buffer-connected>
            <span className="buffer-dot" aria-hidden="true" />{direct ? label : t("crosspost.connectedLabel")} <span className="note">{direct ? "· " + (account.name || t("crosspost.channel")) : t("crosspost.keyEnding", { hint: account.key_hint })}</span>
          </p>
          <div className="buffer-actions">
            <button type="button" className="button outline" disabled={!!busy} onClick={() => void run("refresh", () => api.refresh(account.id || undefined), t("crosspost.channelsUpdated"))}>
              {busy === "refresh" ? t("crosspost.refreshing") : t("crosspost.refreshChannels")}
            </button>
            {confirm === account.id ? <>
              <button type="button" className="button danger" disabled={!!busy} onClick={() => void run("disconnect", () => api.disconnect(account.id || undefined), direct ? t("crosspost.disconnectedProvider", { provider: label }) : t("crosspost.disconnected")).then(() => setConfirm(null))}>
                {t("crosspost.disconnectProvider", { provider: label })}</button>
              <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm(null)}>{t("common.cancel")}</button>
            </> : <button type="button" className="button outline" disabled={!!busy} onClick={() => setConfirm(account.id)}>{t("crosspost.disconnectEllipsis")}</button>}
          </div>
          {confirm === account.id ? <p className="note" role="note">{t("crosspost.disconnectNote")}</p> : null}
        </div>
        );
      })}
      {adding ? <>
        {connectionForm}
        {cancel}
      </> : <>
        <button type="button" className="button outline" disabled={!!busy || accounts.length >= 5} onClick={() => startConnection("buffer")}>
          {accounts.some((account) => !account.provider || account.provider === "buffer") ? t("crosspost.addBuffer") : t("crosspost.connectBuffer")}
        </button>
        {directActions}
      </>}
      <fieldset className="buffer-channels" disabled={!!busy}>
        <legend>{t("crosspost.defaultChannels")}</legend>
        <p className="note">{t("crosspost.defaultsHint")}</p>
        {choosable.length ? <div className="settings-rows" data-grouped>
          {choosable.map((channel) => {
            const detail = serviceName(channel.service) + (channel.account_hint ? " · " + t("crosspost.accountKeyEnding", { hint: channel.account_hint }) : "")
              + (channel.notification_only ? " · " + t("crosspost.detailReminder") : "") + (channel.paused ? " · " + t("crosspost.detailPaused") : "");
            return <SettingsSwitchRow key={channel.id} icon={<ServiceBadge service={channel.service} />} label={channelName(channel)} detail={detail}
              name={`${channelName(channel)} · ${detail}`} checked={defaults.includes(channel.id)} disabled={!!busy}
              onChange={(on) => toggle(channel, on)} />;
          })}
        </div> : <p className="note" role="status">{t("crosspost.noChannels")}</p>}
        {other.length ? <ul className="buffer-other" aria-label={t("crosspost.a11yUnsupportedChannels")}>
          {other.map((channel) => (
            <li key={channel.id}>
              <span className="buffer-channel" aria-disabled="true">
                <ServiceBadge service={channel.service} />
                <span className="buffer-channel-name">{channelName(channel)}<small>{serviceName(channel.service)}{channel.account_hint ? " · " + t("crosspost.accountKeyEnding", { hint: channel.account_hint }) : ""} · {!channel.supported ? t("crosspost.detailUnsupported") : channel.disconnected ? t("crosspost.detailDisconnected") : t("crosspost.detailLocked")}</small></span>
              </span>
            </li>
          ))}
        </ul> : null}
      </fieldset>
      <fieldset className="buffer-mode" disabled={busy === "refresh" || busy === "disconnect"}>
        <legend>{channels.some((channel) => isDirect(channel.service)) ? t("crosspost.delivery") : t("crosspost.sendTo")}</legend>
        {channels.some((channel) => isDirect(channel.service)) ? <p className="note">{t("crosspost.directNowOnlyHint")}</p> : null}
        <SettingsChoiceRows label={channels.some((channel) => isDirect(channel.service)) ? t("crosspost.delivery") : t("crosspost.sendTo")} value={mode}
          disabled={busy === "refresh" || busy === "disconnect"} onChange={(value) => save({ mode: value })}
          options={[
            { value: "now", label: t("crosspost.modeNow"), icon: <SettingsGlyph name="send" /> },
            { value: "queue", label: t("crosspost.modeQueue"), icon: <SettingsGlyph name="clock" /> },
          ]} />
      </fieldset>
      {error ? <p id={id + "-error"} className="buffer-error" role="alert">{error}</p> : null}
      <p className="status" role="status">{status}</p>
    </section>
  );
}
