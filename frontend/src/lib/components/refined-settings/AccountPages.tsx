/**
 * Settings → Account and its pages (docs/specs/account-page.md; boards PhDPage, PhDUser, PhDMail,
 * PhDLoad, PhDKeep, PhDAllow, PhDAsk, PhDDel, approved 1 January 2027): name, username, email,
 * the person's data and leaving. Guests get the same page without username and email.
 * Apple counterpart: apple/SocialHub/Sources/Features/Settings/Refined/RefinedAccountPages.swift.
 */
import { useEffect, useId, useState, type FormEvent, type ReactNode } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import type { DataRequestKind } from "#lib/backend/types";
import { useStore } from "#lib/store";
import { demo, notify } from "#lib/demo";
import { bufferError, bufferState, crosspostApi, serviceName, type BufferView } from "#lib/crosspost";
import { allowNotifications } from "#lib/chat-reminders";
import { currentPosition } from "#lib/places";
import { pushState, refreshPermission } from "#lib/web-push";
import { normalizeUsername, usernameProblem } from "#lib/local-profile";
import { useBilling } from "#lib/upgrade";
import { keptItems } from "#lib/privacy/kept";
import { t } from "#lib/i18n";
import { formatDate, formatList } from "#lib/i18n/format";
import BottomSheet from "../BottomSheet";
import Lucide, { type LucideName } from "../Lucide";
import { useExport } from "../PrivacyDialogs";
import { ReauthDialog } from "../SecuritySettings";
import { SettingsChoiceRows, SettingsInfoRow, SettingsNotice, SettingsRow, SettingsSwitchRow } from "../SettingsRow";
import "./AccountPages.css";

export const CONTACT = "contact@openmates.org";
const tile = (name: LucideName) => <Lucide name={name} size={21} />;
const handleOf = (handle: string) => (handle.startsWith("@") ? handle : `@${handle}`);
const text = (error: unknown) => String((error as Error)?.message ?? error);

/** What went wrong, in words, for the username, email and question pages. */
export function accountError(error: unknown): string {
  const message = text(error);
  const wait = /username_changed_recently_retry_in_(\d+)s/.exec(message);
  if (wait) return t("account.errorUsernameWait", { date: formatDate(Date.now() + Number(wait[1]) * 1000, { day: "numeric", month: "long" }) });
  if (message.includes("username_taken")) return t("account.errorUsernameTaken");
  if (message.includes("account_suspended")) return t("account.errorSuspended");
  if (message.includes("same_email")) return t("account.errorSameEmail");
  if (message.includes("invalid_email")) return t("account.errorEmail");
  if (message.includes("account_conflict")) return t("account.errorEmailUsed");
  if (message.includes("invalid_verification")) return t("settings.errorInvalidCode");
  if (/rate_limited|too_many_attempts|^429/.test(message)) return t("settings.errorTooManyAttempts");
  return t("common.errorGeneric");
}

function Section({ title, hue, children, id }: { title: string; hue?: string; children: ReactNode; id: string }) {
  return <section className="settings-menu-section" data-account-section={id} aria-labelledby={`account-${id}`} style={hue ? { "--settings-hue": hue } as React.CSSProperties : undefined}>
    <h3 className="settings-menu-caption" id={`account-${id}`}>{title}</h3>
    <ul className="settings-rows settings-groups" data-grouped="">{children}</ul>
  </section>;
}
/** `own`: the row shows the person's own text, however long it is. */
const Item = ({ id, own, children }: { id: string; own?: boolean; children: ReactNode }) => <li data-settings-group={id} data-user-content={own || undefined}>{children}</li>;

/** The facts under a field: an icon and one sentence each. */
function Facts({ items }: { items: [LucideName, string][] }) {
  return <ul className="account-facts">
    {items.map(([icon, line]) => <li key={icon}><Lucide name={icon} size={22} /><span>{line}</span></li>)}
  </ul>;
}

export interface AccountPageProps {
  /** Username and email exist (an account, or the demo). */
  account: boolean;
  open: (page: string) => void;
  onName: () => void;
  onLogIn?: () => void;
  onDevices?: () => void;
  onModeration?: () => void;
}

/** PhDPage. */
export function AccountPage({ account, open, onName, onLogIn, onDevices, onModeration }: AccountPageProps) {
  useStore();
  const [email, setEmail] = useState("");
  useEffect(() => {
    let alive = true;
    if (account) void backend().account?.email().then((value) => { if (alive) setEmail(value ?? ""); }, () => {});
    return () => { alive = false; };
  }, [account]);
  const name = demo.me.privateName || demo.me.name;
  return <>
    <Section id="you" title={t("settings.refinedYou")}>
      <Item id="name" own><SettingsRow icon={tile("user-round")} label={t("account.name")} detail={name} testId="account-name" onClick={onName} /></Item>
      {account ? <Item id="username" own><SettingsRow icon={tile("at-sign")} label={t("account.username")} detail={demo.me.handle ? handleOf(demo.me.handle) : undefined}
        testId="account-username" onClick={() => open("username")} /></Item> : null}
      {account ? <Item id="email" own><SettingsRow icon={tile("mail")} label={t("account.email")} detail={email || undefined} testId="account-email" onClick={() => open("email")} /></Item> : null}
      {onLogIn ? <Item id="log-in"><SettingsRow icon={tile("log-in")} label={t("settings.logIn")} testId="menu-log-in" onClick={onLogIn} /></Item> : null}
      {onDevices ? <Item id="devices"><SettingsRow icon={tile("log-out")} label={t("settings.accountSyncLogout")} testId="account-sheet" onClick={onDevices} /></Item> : null}
    </Section>
    <Section id="data" title={t("settings.psYourData")} hue="var(--settings-safety)">
      <Item id="download"><SettingsRow icon={tile("download")} label={t("account.download")} detail={t("account.downloadDetail")} testId="menu-export-data" onClick={() => open("download")} /></Item>
      <Item id="keep"><SettingsRow icon={tile("eye")} label={t("account.keep")} detail={t("account.keepDetail")} testId="account-keep" onClick={() => open("keep")} /></Item>
      <Item id="allowed"><SettingsRow icon={tile("circle-check")} label={t("account.allowed")} detail={t("account.allowedDetail")} testId="account-allowed" onClick={() => open("allowed")} /></Item>
      <Item id="ask"><SettingsRow icon={tile("hand")} label={t("account.ask")} detail={t("account.askDetail")} testId="account-ask" onClick={() => open("ask")} /></Item>
      {onModeration ? <Item id="moderation"><SettingsRow icon={tile("flag")} label={t("settings.moderationStatus")} testId="moderation-status" onClick={onModeration} /></Item> : null}
    </Section>
    <Section id="leave" title={t("account.leave")}>
      <Item id="delete"><SettingsRow icon={tile("trash-2")} tone="danger" label={t("settings.groupDelete")} detail={t("account.deleteDetail")} testId="account-delete" onClick={() => open("delete")} /></Item>
    </Section>
  </>;
}

/** PhDUser. */
export function UsernamePage({ onDone }: { onDone: () => void }) {
  const id = useId();
  const current = demo.me.handle.replace(/^@/, "");
  const [value, setValue] = useState("");
  const [check, setCheck] = useState<{ available: boolean; suggestions: string[] } | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const problem = value && value !== current ? usernameProblem(value) : "";
  const usable = !!value && value !== current && !problem;
  useEffect(() => {
    setCheck(null);
    if (!usable) return;
    let alive = true;
    const timer = setTimeout(() => {
      void backend().account?.checkUsername(value).then((result) => { if (alive) setCheck(result); }, () => {});
    }, 300);
    return () => { alive = false; clearTimeout(timer); };
  }, [value]);
  async function save(event: FormEvent) {
    event.preventDefault();
    if (!usable || busy || check?.available === false) return;
    setBusy(true);
    setError("");
    try {
      await backend().account!.changeUsername(value);
      notify(t("account.usernameSaved", { username: value }));
      onDone();
    } catch (failure) {
      setError(accountError(failure));
      setBusy(false);
    }
  }
  const state = problem || (check ? t(check.available ? "account.free" : "account.taken") : "");
  return <form className="account-page" onSubmit={save} noValidate data-component="UsernamePage">
    <div className="account-field">
      <label htmlFor={id}>{t("account.newUsername")}</label>
      <div className="account-input" data-invalid={!!problem || check?.available === false || undefined}>
        <span aria-hidden="true">@</span>
        <input id={id} value={value} placeholder={current} autoComplete="off" autoCapitalize="none" spellCheck={false} aria-describedby={`${id}-state`}
          onChange={(event) => { setValue(normalizeUsername(event.currentTarget.value)); setError(""); }} />
        {check?.available ? <span className="account-free"><Lucide name="check" size={18} />{t("account.free")}</span> : null}
      </div>
      <p id={`${id}-state`} className={check?.available ? "visually-hidden" : "account-problem"} role="status">{state}</p>
      {check && !check.available && check.suggestions.length ? <div className="account-suggestions" role="group" aria-label={t("onboarding.a11yUsernameSuggestions")}>
        {check.suggestions.map((name) => <button key={name} type="button" className="button" onClick={() => setValue(name)}>@{name}</button>)}
      </div> : null}
    </div>
    <Facts items={[
      ["users", t("account.usernamePeople")],
      ["link", t("account.usernameLinks")],
      ["shield-check", t("account.usernameHeld", { username: current })],
      ["clock", t("account.usernameAgain")],
    ]} />
    {error ? <p className="account-problem" role="alert">{error}</p> : null}
    <button type="submit" className="account-main" disabled={!usable || busy || check?.available === false}>{t("common.save")}</button>
  </form>;
}

/** PhDMail: a fresh login check, a code to the new address, then the change. */
export function EmailPage({ onDone }: { onDone: () => void }) {
  const id = useId();
  const security = backend().security;
  const [current, setCurrent] = useState("");
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [verification, setVerification] = useState("");
  const [asking, setAsking] = useState<null | (() => Promise<void>)>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => { void backend().account?.email().then((value) => setCurrent(value ?? ""), () => {}); }, []);
  async function run(change: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      await change();
    } catch (failure) {
      if (security && text(failure).includes("reauthentication_required")) setAsking(() => change);
      else setError(accountError(failure));
    } finally {
      setBusy(false);
    }
  }
  const address = email.trim();
  const sendCode = async () => {
    const sent = await backend().account!.sendEmailCode(address);
    setCode("");
    setVerification(sent.verification_id);
  };
  const change = async () => {
    await backend().account!.changeEmail(address, verification, code);
    notify(t("account.emailSaved", { email: address }));
    onDone();
  };
  function submit(event: FormEvent) {
    event.preventDefault();
    if (busy) return;
    if (!/^\S+@\S+\.\S+$/.test(address)) return setError(t("account.errorEmail"));
    void run(verification ? change : sendCode);
  }
  // The login check is a form of its own, beside this one: inside, its submit would send this one too.
  return <><form className="account-page" onSubmit={submit} noValidate data-component="EmailPage" data-step={verification ? "code" : "address"}>
    {current ? <p className="account-now">{t("account.emailNow", { email: current })}</p> : null}
    {verification ? <>
      <p className="account-now">{t("account.codeSent", { email: address })}</p>
      <div className="account-field">
        <label htmlFor={id}>{t("settings.codeFromEmail")}</label>
        <div className="account-input"><input id={id} key="code" autoFocus inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code}
          onChange={(event) => { setCode(event.currentTarget.value.replace(/\D/g, "")); setError(""); }} /></div>
      </div>
      <button type="button" className="account-quiet" disabled={busy} onClick={() => void run(sendCode)}>{t("settings.sendNewCode")}</button>
      <button type="button" className="account-quiet" disabled={busy} onClick={() => { setVerification(""); setError(""); }}>{t("account.otherEmail")}</button>
    </> : <>
      <div className="account-field">
        <label htmlFor={id}>{t("account.newEmail")}</label>
        <div className="account-input"><input id={id} key="address" type="email" autoComplete="email" autoCapitalize="none" spellCheck={false} maxLength={254} value={email}
          onChange={(event) => { setEmail(event.currentTarget.value); setError(""); }} /></div>
      </div>
      <Facts items={[
        ["key-round", t("account.emailCheck")],
        ["mail", t("account.emailCode")],
        ["shield-check", t("account.emailNote")],
      ]} />
    </>}
    {error ? <p className="account-problem" role="alert">{error}</p> : null}
    <button type="submit" className="account-main" disabled={busy || !address || (!!verification && code.length !== 6)}>{verification ? t("account.useEmail") : t("account.goOn")}</button>
  </form>
  {asking && security ? <ReauthDialog security={security} onClose={() => setAsking(null)} onDone={() => { const next = asking; setAsking(null); void run(next); }} /> : null}
  </>;
}

/** PhDLoad. */
export function DownloadPage() {
  const { run, busy, progress, done, error } = useExport(backend().privacy);
  return <div className="account-page" data-component="DownloadPage">
    <section className="account-hero">
      <h3>{t("account.downloadDetail")}</h3>
      <ul>
        {([["users", t("account.inPeople")], ["message-circle", t("account.inChats")], ["image", t("account.inPosts")], ["credit-card", t("account.inRest")]] as [LucideName, string][])
          .map(([icon, line]) => <li key={icon}><Lucide name={icon} size={22} /><span>{line}</span></li>)}
      </ul>
    </section>
    <button type="button" className="account-main" disabled={busy} onClick={() => void run()}><Lucide name="download" size={22} />{busy ? t("account.downloading") : t("account.downloadNow")}</button>
    {progress ? <div className="account-progress" role="status" aria-live="polite">
      <progress max={1} value={progress.fraction} aria-label={t("privacy.a11yExportProgress")} />
      <span>{done ? t("privacy.exportSavedName", { name: done.name }) : progress.label}</span>
    </div> : null}
    {error ? <p className="account-problem" role="alert">{error}</p> : null}
    <Facts items={[
      ["globe", t("account.downloadBrowser")],
      ["lock", t("account.downloadDevice")],
      ["file-text", t("account.downloadLeftOut")],
    ]} />
  </div>;
}

/** PhDKeep: the facts live in lib/privacy/kept.ts, shared with the test that guards them. */
export function KeepPage({ account, onPolicy }: { account: boolean; onPolicy: () => void }) {
  return <div className="account-page" data-component="KeepPage">
    {(["sealed", "open"] as const).map((group) => <section key={group} className="account-kept" aria-labelledby={`kept-${group}`}>
      <h3 id={`kept-${group}`}>{t(group === "sealed" ? "account.sealedTitle" : "account.openTitle")}</h3>
      <p>{t(group === "sealed" ? "account.sealedNote" : "account.openNote")}</p>
      <ul>
        {keptItems(account).filter((item) => item.group === group).map((item) => <li key={item.id} data-kept={item.id}>
          <span className="settings-row-icon" aria-hidden="true">{tile(item.icon)}</span>
          <div>
            <strong>{t(item.what)}</strong>
            <span>{t(item.why)}</span>
            <span className="account-until"><Lucide name="clock" size={15} />{t(item.until)}</span>
          </div>
        </li>)}
      </ul>
    </section>)}
    <button type="button" className="account-quiet" onClick={onPolicy}>{t("account.keepPolicy")}</button>
  </div>;
}

type Permission = "geolocation" | "camera" | "microphone";
type Allowed = PermissionState | "unknown";
const PERMISSIONS: { id: Permission; icon: LucideName; label: "account.location" | "account.camera" | "account.microphone"; why: "account.locationWhy" | "account.cameraWhy" | "account.microphoneWhy" }[] = [
  { id: "geolocation", icon: "map-pin", label: "account.location", why: "account.locationWhy" },
  { id: "camera", icon: "camera", label: "account.camera", why: "account.cameraWhy" },
  { id: "microphone", icon: "mic", label: "account.microphone", why: "account.microphoneWhy" },
];
async function ask(permission: Permission) {
  if (permission === "geolocation") return void await currentPosition();
  const stream = await navigator.mediaDevices.getUserMedia(permission === "camera" ? { video: true } : { audio: true });
  stream.getTracks().forEach((track) => track.stop());
}

/** PhDAllow. A page can ask the browser for a permission but never give one back: then it says where. */
export function AllowedPage({ account }: { account: boolean }) {
  useStore();
  const [states, setStates] = useState<Partial<Record<Permission, Allowed>>>({});
  const [note, setNote] = useState("");
  const [view, setView] = useState<BufferView | null>(bufferState.view);
  const [stopping, setStopping] = useState<{ id: string; name: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const api = account ? crosspostApi() : undefined;
  useEffect(() => {
    let alive = true;
    const watched: PermissionStatus[] = [];
    refreshPermission();
    for (const { id } of PERMISSIONS) {
      const set = (state: Allowed) => { if (alive) setStates((now) => ({ ...now, [id]: state })); };
      void Promise.resolve().then(() => navigator.permissions.query({ name: id as PermissionName })).then((status) => {
        set(status.state);
        status.onchange = () => set(status.state);
        watched.push(status);
      }, () => set("unknown"));
    }
    void api?.get().then((next) => { bufferState.view = next; if (alive) setView(next); }, () => {});
    return () => { alive = false; watched.forEach((status) => { status.onchange = null; }); };
  }, []);
  const change = (on: boolean, request: () => Promise<unknown>) => {
    setNote("");
    if (!on) setNote(t("account.browserOff"));
    else void request().catch(() => setNote(t("account.browserBlocked")));
  };
  const connected = api && view?.connected ? view.accounts ?? [{ id: "", key_hint: "", provider: "buffer" as const }] : [];
  const since = view?.connected_at ? t("account.connectedOn", { date: formatDate(Date.parse(view.connected_at), { day: "numeric", month: "long" }) }) : t("account.connected");
  const networks = [...new Set((view?.channels ?? []).map(({ service }) => serviceName(service)))];
  async function stop() {
    setBusy(true);
    try {
      const next = await api!.disconnect(stopping!.id || undefined);
      bufferState.view = next;
      setView(next);
    } catch (failure) {
      setNote(bufferError(failure));
    }
    setStopping(null);
    setBusy(false);
  }
  return <div className="account-page account-data" data-component="AllowedPage">
    <Facts items={[["hand", t("account.allowedIntro")]]} />
    <section className="settings-menu-section" aria-labelledby="allowed-device">
      <h3 className="settings-menu-caption" id="allowed-device">{t("account.onThisDevice")}</h3>
      <div className="settings-rows" data-grouped="">
        {PERMISSIONS.map(({ id, icon, label, why }) => states[id] === "unknown"
          ? <SettingsInfoRow key={id} icon={tile(icon)} label={t(label)} detail={t("account.browserAsks")} testId={`allowed-${id}`} />
          : <SettingsSwitchRow key={id} icon={tile(icon)} label={t(label)} detail={t(why)} checked={states[id] === "granted"} disabled={!states[id]}
            testId={`allowed-${id}`} onChange={(on) => change(on, () => ask(id))} />)}
        {pushState.permission === "unsupported" ? null : <SettingsSwitchRow icon={tile("bell")} label={t("account.notifications")} detail={t("account.notificationsWhy")}
          checked={pushState.permission === "granted"} testId="allowed-notifications"
          onChange={(on) => change(on, async () => { await allowNotifications(); refreshPermission(); if (pushState.permission !== "granted") throw new Error("denied"); })} />}
      </div>
      <div role="status">{note ? <SettingsNotice>{note}</SettingsNotice> : null}</div>
    </section>
    {connected.length ? <section className="settings-menu-section" aria-labelledby="allowed-networks">
      <h3 className="settings-menu-caption" id="allowed-networks">{t("account.otherNetworks")}</h3>
      <div className="settings-rows" data-grouped="">
        {connected.map((one) => {
          const name = serviceName(one.provider ?? "buffer");
          return <SettingsSwitchRow key={one.id} icon={tile("target")} label={t("account.postTo", { network: name })} detail={since} checked disabled={busy}
            testId={`allowed-network-${one.provider ?? "buffer"}`} onChange={() => setStopping({ id: one.id, name })} />;
        })}
      </div>
      {networks.length ? <p className="account-hint">{t("account.reaches", { networks: formatList(networks) })}</p> : null}
    </section> : null}
    {stopping ? <BottomSheet heading={t("account.stopTitle", { network: stopping.name })} onClose={() => setStopping(null)} className="settings-sheet" data-component="AllowedPage">
      <div className="settings-sheet-body account-page">
        <p>{t("crosspost.disconnectNote")}</p>
        <button type="button" className="account-main" data-tone="danger" disabled={busy} onClick={() => void stop()}>{t("crosspost.disconnectProvider", { provider: stopping.name })}</button>
      </div>
    </BottomSheet> : null}
  </div>;
}

const REQUESTS: [DataRequestKind, LucideName, "account.askObject" | "account.askPause" | "account.askWrong" | "account.askOther", "account.askObjectDetail" | "account.askPauseDetail" | "account.askWrongDetail" | "account.askOtherDetail"][] = [
  ["object", "ban", "account.askObject", "account.askObjectDetail"],
  ["pause", "clock", "account.askPause", "account.askPauseDetail"],
  ["correct", "pencil", "account.askWrong", "account.askWrongDetail"],
  ["question", "circle-help", "account.askOther", "account.askOtherDetail"],
];

/** PhDAsk. */
export function AskPage({ account }: { account: boolean }) {
  const id = useId();
  const [kind, setKind] = useState<DataRequestKind | null>(null);
  const [message, setMessage] = useState("");
  const [email, setEmail] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [reference, setReference] = useState("");
  // A guest who never went online has nothing with us to ask about; an email still reaches a person.
  const reachable = !REAL_BACKEND || account || !!backend().privacy?.hasServerIdentity();
  const ready = !!kind && !!message.trim() && (account || /^\S+@\S+\.\S+$/.test(email.trim()));
  if (!reachable) return <div className="account-page" data-component="AskPage" data-step="guest">
    <p className="account-now">{t("account.askGuest")}</p>
    <a className="account-main" href={`mailto:${CONTACT}`}><Lucide name="mail" size={20} />{CONTACT}</a>
  </div>;
  if (reference) return <div className="account-page" data-component="AskPage" data-step="sent">
    <div className="account-card" role="status"><h3>{t("account.askSent")}</h3><p>{t("account.askAnswer")}</p><p className="account-hint">{t("requests.removalReferenceLabel")} {reference}</p></div>
  </div>;
  return <form className="account-page account-data" noValidate data-component="AskPage" data-step="form" onSubmit={async (event) => {
    event.preventDefault();
    if (!ready || busy) return;
    setBusy(true);
    setError("");
    try {
      setReference((await backend().account!.ask({ kind: kind!, message: message.trim(), email: account ? undefined : email.trim() })).id);
    } catch (failure) {
      setError(accountError(failure));
      setBusy(false);
    }
  }}>
    <SettingsChoiceRows<DataRequestKind | ""> label={t("account.ask")} value={kind ?? ""} onChange={(next) => setKind(next || null)}
      options={REQUESTS.map(([value, icon, label, detail]) => ({ value, icon: tile(icon), label: t(label), detail: t(detail) }))} />
    <textarea aria-label={t("account.askWhat")} placeholder={t("account.askWhat")} rows={3} maxLength={4000} value={message} onChange={(event) => setMessage(event.currentTarget.value)} />
    {account ? null : <div className="account-field">
      <label htmlFor={`${id}-email`}>{t("account.askEmail")}</label>
      <div className="account-input"><input id={`${id}-email`} type="email" autoComplete="email" maxLength={254} value={email} onChange={(event) => setEmail(event.currentTarget.value)} /></div>
    </div>}
    <Facts items={[["user-round", t("account.askAnswer")]]} />
    {error ? <p className="account-problem" role="alert">{error}</p> : null}
    <button type="submit" className="account-main" disabled={!ready || busy}><Lucide name="send" size={20} />{t("common.send")}</button>
  </form>;
}

/** Typed the same in every language. */
const CONFIRM = "DELETE"; // i18n-ignore: the word to type

/** PhDDel. Typing DELETE here; the login check and the deletion itself are in DeleteAccountDialog. */
export function DeletePage({ account, onDownload, onDelete }: { account: boolean; onDownload: () => void; onDelete: () => void }) {
  const id = useId();
  const billing = useBilling();
  const [typed, setTyped] = useState("");
  const [error, setError] = useState("");
  const subscription = account ? billing?.subscription : null;
  const paid = subscription?.entitled ? subscription.source ?? billing?.source : null;
  const list = (items: [LucideName, string][]) => <ul>{items.map(([icon, line], index) => <li key={index}><Lucide name={icon} size={20} /><span>{line}</span></li>)}</ul>;
  return <form className="account-page" noValidate data-component="DeletePage" onSubmit={(event) => {
    event.preventDefault();
    if (typed.trim().toUpperCase() !== CONFIRM) return setError(t("privacy.typeDeleteError"));
    setError("");
    onDelete();
  }}>
    <section className="account-card" data-account-gone>
      <h3>{t("account.goneTitle")}</h3>
      {list([["check", t("account.gonePeople")], ["check", t("account.goneContent")], ...(account ? [["check", t("account.goneBackup")] as [LucideName, string]] : [])])}
    </section>
    <section className="account-card">
      <h3>{t("account.staysTitle")}</h3>
      {list([
        ["message-circle", t("account.staysMessages")],
        ...(account ? [["target", t("account.staysNetworks")], ["receipt", t("account.staysInvoices")]] as [LucideName, string][] : []),
        ["flag", t("account.staysReports")],
        ["hard-drive", t("account.staysCopies")],
      ])}
    </section>
    {paid ? <section className="account-card" data-subscription={paid}>
      <h3>{t(paid === "apple" ? "account.appleTitle" : "account.subscriptionTitle")}</h3>
      <p>{t(paid === "apple" ? "account.appleText" : "account.subscriptionText")}</p>
      {paid === "apple" ? <a className="account-quiet" href="https://apps.apple.com/account/subscriptions" target="_blank" rel="noreferrer">{t("account.openApple")}</a> : null}
    </section> : null}
    <div className="account-field">
      <label htmlFor={id}>{t("account.typeDelete")}</label>
      <div className="account-input"><input id={id} value={typed} placeholder={CONFIRM} autoCapitalize="characters" autoComplete="off" spellCheck={false}
        aria-describedby={`${id}-error`} onChange={(event) => { setTyped(event.currentTarget.value); setError(""); }} /></div>
      <p id={`${id}-error`} className="account-problem" role="alert">{error}</p>
    </div>
    <button type="submit" className="account-main" data-tone="danger" data-incomplete={typed.trim().toUpperCase() !== CONFIRM || undefined}>
      <Lucide name="trash-2" size={20} />{t(account ? "account.deleteNow" : "account.deleteNowGuest")}</button>
    <button type="button" className="account-quiet" data-tone="warm" onClick={onDownload}><Lucide name="download" size={20} />{t("account.downloadFirst")}</button>
  </form>;
}
