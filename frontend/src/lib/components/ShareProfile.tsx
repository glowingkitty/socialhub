import {
  Fragment,
  useEffect,
  useState,
  useRef,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./ShareProfile.css";
import ShareLook from "./ShareLook";
import { REFINED } from "#lib/refined";
import Icon from "./Icon";
import { sectionHref } from "#lib/navigation";
import QRCode from "qrcode";
import { demo, saveDemo, ui } from "#lib/demo";
import type { MeetingPlace, Person } from "#lib/types";
import { avatarSrc } from "#lib/media";
import { backend, REAL_BACKEND } from "#lib/backend";
import { connectionQrText } from "#lib/connection-qr";
import type { QrUpcoming } from "#lib/backend/types";
import { ownCodeMetHint } from "#lib/met-context";
import { events, record } from "#lib/diagnostics/log";
import { friendlyError } from "#lib/backend/errors";
import PersonIcon from "./PersonIcon";
import { social, type PendingRequest } from "#lib/social";
import { demoRequests } from "#lib/demo-requests";
import { goto } from "#lib/router";
import { t, useLanguage, type MessageKey, type MessageParams } from "#lib/i18n";

/** A message key without placeholders (keys built from data are cast to it). */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

/** Channel and quick-preset ids (stored in share presets; English) → their UI text. */
const CHANNEL_LABELS: Record<string, PlainKey> = {
  "Public profile": "profile.channelPublicProfile", Phone: "profile.channelPhone", Email: "profile.channelEmail",
};
const PRESET_LABELS: Record<string, PlainKey> = { "Just saying hello": "profile.presetHello", "Keep in touch": "profile.presetKeepInTouch" };
const channelLabel = (id: string) => (CHANNEL_LABELS[id] ? t(CHANNEL_LABELS[id]) : id);
interface Props {
  person?: Person;
  onClose: () => void;
  /** Where Back returns to (the screen Share was opened from). */
  backLabel?: string;
  /** Refined design, previews: a fixed meeting place and the first view. */
  place?: MeetingPlace | null;
  start?: "code" | "scan";
}
/** When this tab last synced the QR in the background (ShareProfile `sync`). */
let lastQrSync = 0;

export default function ShareProfile(props: Props) {
  useStore();
  useLanguage();
  const { person = demo.me, onClose } = props;
  const backLabel = props.backLabel ?? t("common.people");
  const qrReadyMs = useRef(-1);
  let qrRef = useLocalValue(""),
    shareUrlRef = useLocalValue(""),
    statusRef = useLocalValue(""),
    channelRef = useLocalValue("");
  let settingsRef = useLocalValue(false),
    inviteRef = useLocalValue<string>("");
  const [inviteBusy, setInviteBusy] = useState(false);
  // Who just connected by scanning (PA-30): shown at once, with Remove and block.
  const [scanNotice, setScanNotice] = useState<PendingRequest | null>(null);
  const [removing, setRemoving] = useState(false);
  let selectedRef = useLocalValue(["Public profile"]), // i18n-ignore: channel id
    presetRef = useLocalValue("Just saying hello"); // i18n-ignore: preset id
  const gestures = useLocalValue({ touchY: 0, swipeX: 0, swipeY: 0 });
  let active =
    demo.sharePresets.find((p) => p.id === demo.activeSharePreset) ||
    demo.sharePresets[0];
  // The real build shares the rotating, server-signed connection QR of this device instead of
  // the demo's profile link; the rest of the screen stays the same.
  const connections = REAL_BACKEND && person.id === "me" ? backend().connectionCodes : undefined;
  const live = !!connections;
  // The private name and photo (how you introduce yourself), never the public username.
  let displayName = live
    ? person.privateName || person.name
    : person.id === "me" ? active.displayName : person.name.split(" ")[0];
  const photo = avatarSrc(person);
  const profileLinks = backend().profileLinks;
  // Your profile link (docs/specs/profile-links.md), accounts only: guests and signed-out visitors
  // connect by the QR code alone. Reset lives in Settings → Privacy and security.
  const canInvite = person.id === "me" && !!profileLinks?.available();
  const pending = person.id === "me" ? (REAL_BACKEND ? social.incoming.length : demoRequests().length) : 0;
  function switchPreset(id: string) {
    demo.activeSharePreset = id;
    selectedRef.current = [
      ...(demo.sharePresets.find((p) => p.id === id)?.channels || [
        "Public profile", // i18n-ignore: channel id
      ]),
    ];
    saveDemo();
    statusRef.current = t("profile.sharingAs", { name: demo.sharePresets.find((p) => p.id === id)?.displayName || displayName });
  }
  function nextPreset(direction: number) {
    const index = demo.sharePresets.findIndex(
      (p) => p.id === demo.activeSharePreset,
    );
    switchPreset(
      demo.sharePresets[
        (index + direction + demo.sharePresets.length) %
          demo.sharePresets.length
      ].id,
    );
  }
  function remember() {
    if (person.id === "me") {
      active.channels = [...selectedRef.current];
      saveDemo();
    }
  }
  const channels = [ // i18n-ignore: channel ids, shown through channelLabel
    "Public profile", // i18n-ignore: channel id
    "Phone",
    "Email",
    "Signal",
    "Instagram",
    "WhatsApp",
  ];
  let contactMethods = [
    {
      name: "Phone",
      asset: "/figma/profile-share-group49.svg",
      value: person.contacts?.phone || "+49 30 5550 1234",
    },
    {
      name: "Signal",
      asset: "/figma/profile-share-group50.svg",
      value: person.contacts?.signal || `@${person.handle}.01`,
    },
    {
      name: "Instagram",
      asset: "/figma/profile-share-group51.svg",
      value: person.contacts?.instagram || `@${person.handle}.makes`,
    },
  ];
  useEffect(() => {
    if (person.id === "me") selectedRef.current = [...active.channels];
  }, []);
  useEffect(() => {
    if (!connections) return;
    let active = true;
    let timer: ReturnType<typeof setTimeout>;
    const opened = performance.now();
    let synced = false;
    const show = async (token: string, profileKey: string | null | undefined, username: string, once?: string) => {
      const url = connectionQrText(token, username, profileKey, undefined, await ownCodeMetHint(), once);
      if (url === shareUrlRef.current) return;
      const image = await QRCode.toDataURL(url, {
        width: 230, margin: 1, errorCorrectionLevel: "M", color: { dark: "#000000", light: "#ffffff" },
      });
      if (!active) return;
      qrRef.current = image;
      shareUrlRef.current = url;
      statusRef.current = "";
      // Time to QR on open (docs/specs/offline-qr.md: target under 100 ms), read by tests.
      if (qrReadyMs.current < 0) {
        qrReadyMs.current = Math.round(performance.now() - opened);
        // Numbers only, in the consented diagnostics a problem report can carry.
        record(events.startup, 5, qrReadyMs.current, 0);
      }
    };
    // Online in the background: registers or rotates this device's QR key and publishes the
    // private profile. It never holds up the code, and runs at most every 10 minutes and only
    // with a network, so a slow connection never delays the rotation.
    const sync = () => {
      if (synced || !navigator.onLine || Date.now() - lastQrSync < 600_000) return;
      synced = true;
      lastQrSync = Date.now();
      void connections.create().then((code) => {
        connections.refreshMaterial?.();
        if (active && !code.token.startsWith("v1.")) upcoming = [];
      }).catch(() => {});
    };
    // Codes made on this device for each 25-second slot, a few slots ahead: shown at once,
    // also offline, and rotated here by the clock even while the core is busy.
    let upcoming: QrUpcoming[] = [];
    let shown = "";
    let profileKey: string | null | undefined;
    const refill = async () => {
      // From the QR worker first (material in memory, never behind a network call), then
      // through the core.
      const local = (await connections.instant?.()) ?? (await connections.local());
      if (!local) return false;
      upcoming = local.upcoming;
      profileKey = local.profile_key;
      // A sealed one-time copy per code, in the background (decision B, PA-29).
      connections.publishCopies?.(upcoming);
      return true;
    };
    const refresh = async () => {
      try {
        const now = Date.now();
        upcoming = upcoming.filter((code) => code.ends_at_ms > now);
        if (!upcoming.length && !(await refill())) {
          // No QR key on this device yet: the server's code, which also registers the key.
          synced = true;
          const { token, refresh_in_ms, profile_key, username } = await connections.create();
          await show(token, profile_key, username ?? "");
          if (!active) return;
          timer = setTimeout(refresh, Math.max(1000, refresh_in_ms));
          return;
        }
        if (!active) return;
        const code = upcoming.find((c) => c.starts_at_ms <= Date.now()) ?? upcoming[0];
        shown = code.token;
        await show(code.token, profileKey, "", code.once);
        if (!active) return;
        timer = setTimeout(refresh, Math.max(250, code.ends_at_ms - Date.now() + 50));
        if (upcoming.length <= 3) void refill().catch(() => {});
        sync();
      } catch (error) {
        if (!active) return;
        qrRef.current = "";
        shareUrlRef.current = "";
        if ((error as Error).message === "profile_required") {
          onClose();
          return;
        }
        statusRef.current = t("profile.qrRetrying", { error: friendlyError(error, t("profile.qrFailed")) });
        timer = setTimeout(refresh, 5000);
      }
    };
    void refresh();
    // A changed profile key reaches the next batch (local; queued behind other core work).
    connections.refreshMaterial?.();
    // A scan answers at once (long-poll): the used code goes away right now and the next one
    // shows; then who connected (their sealed introduction).
    const stopWatch = connections.watchScans?.(() => {
      upcoming = upcoming.filter((code) => code.token !== shown);
      clearTimeout(timer);
      void refresh();
      void connections.scanned?.().then((row) => {
        if (active && row) setScanNotice(row);
      }).catch(() => {});
    });
    return () => { active = false; clearTimeout(timer); stopWatch?.(); };
  }, [connections]);
  useEffect(() => {
    if (typeof window === "undefined" || live) return;
    const url = new URL(
      sectionHref(person.id === "me" ? "profile" : "people", {
        url: window.location.origin + "/",
        palette: ui.palette,
        query:
          person.id === "me"
            ? {}
            : { person: person.id, panel: `profile:${person.id}` },
      }),
      window.location.origin,
    );
    if (person.id === "me") {
      url.searchParams.set("preset", active.id);
      url.searchParams.set("name", active.displayName);
    }
    shareUrlRef.current = url.href;
    let current = true;
    QRCode.toDataURL(shareUrlRef.current, {
      width: 230,
      margin: 1,
      errorCorrectionLevel: "M",
      color: { dark: "#000000", light: "#ffffff" },
    })
      .then((value) => {
        if (current) qrRef.current = value;
      })
      .catch(
        () => (statusRef.current = t("profile.qrUnavailable")),
      );
    return () => {
      current = false;
    };
  }, [person.id, active.id, active.displayName, ui.palette]);
  function applyPreset(value: string) {
    presetRef.current = value;
    selectedRef.current =
      value === "Keep in touch" // i18n-ignore: preset id
        ? ["Public profile", "Email"] // i18n-ignore: channel ids
        : ["Public profile"]; // i18n-ignore: channel id
    remember();
  }
  function toggle(value: string) {
    selectedRef.current = selectedRef.current.includes(value)
      ? selectedRef.current.filter((v) => v !== value)
      : [...selectedRef.current, value];
    remember();
  }
  async function copy() {
    try {
      await navigator.clipboard.writeText(shareUrlRef.current);
      statusRef.current = t("profile.linkCopied");
    } catch {
      settingsRef.current = true;
      statusRef.current = t("profile.copyManually");
    }
  }
  async function removeScanner() {
    if (!scanNotice || !connections?.removeAndBlock) return;
    setRemoving(true);
    try {
      await connections.removeAndBlock(scanNotice.personId);
      statusRef.current = t("profile.scanRemoved", { name: scanNotice.name });
      setScanNotice(null);
    } catch (error) {
      statusRef.current = friendlyError(error, t("profile.scanRemoveFailed"));
    } finally {
      setRemoving(false);
    }
  }
  function openRequests() {
    onClose();
    void goto(sectionHref("people", { preservePanel: false }));
  }
  async function link() {
    if (!profileLinks) throw new Error("Profile links aren’t available.");
    inviteRef.current ||= await profileLinks.own();
    return inviteRef.current;
  }
  /** The share sheet where there is one (phones), else copy: one link for everyone. */
  async function shareInvite() {
    setInviteBusy(true);
    try {
      const url = await link();
      const text = t("profile.shareText");
      if (typeof navigator.share === "function" && matchMedia("(pointer: coarse)").matches) {
        try {
          await navigator.share({ title: "SocialHub", text, url }); // i18n-ignore: app name
          return;
        } catch (error) {
          if ((error as DOMException)?.name === "AbortError") return;
        }
      }
      await navigator.clipboard.writeText(url);
      statusRef.current = t("profile.profileLinkCopied");
    } catch (error) {
      statusRef.current = friendlyError(error, t("profile.profileLinkFailed"));
    } finally {
      setInviteBusy(false);
    }
  }
  async function copyInvite() {
    setInviteBusy(true);
    try {
      await navigator.clipboard.writeText(await link());
      statusRef.current = t("profile.profileLinkCopied");
    } catch (error) {
      statusRef.current = friendlyError(error, t("profile.profileLinkCopyFailed"));
    } finally {
      setInviteBusy(false);
    }
  }
  if (REFINED) return <ShareLook name={displayName} qr={qrRef.current} qrAlt={t(live ? "profile.qrAltLive" : "profile.qrAltDemo")} qrMs={live ? qrReadyMs.current : undefined}
    status={statusRef.current} onCopyCode={live ? () => void copy() : undefined}
    onShare={canInvite ? () => void shareInvite() : live ? undefined : () => void copy()} shareBusy={inviteBusy}
    pending={pending} onPending={openRequests} onClose={onClose} backLabel={backLabel} place={props.place} start={props.start} />;
  return (
    <>
      <section
        onTouchStart={(e) => {
          gestures.current.swipeX = e.changedTouches[0].clientX;
          gestures.current.swipeY = e.changedTouches[0].clientY;
        }}
        onTouchEnd={(e) => {
          const dx = e.changedTouches[0].clientX - gestures.current.swipeX,
            dy = e.changedTouches[0].clientY - gestures.current.swipeY;
          if (!live && person.id === "me" && Math.abs(dx) > 60 && Math.abs(dy) < 45)
            nextPreset(dx < 0 ? 1 : -1);
        }}
        aria-label={t("profile.shareProfile")}
        data-node-id={"3:513"}
        className={["share-profile", pending ? "has-pending" : "", live ? "share-live" : "", canInvite ? "can-invite" : ""].filter(Boolean).join(" ")}
        style={
          {
            "--preset-surface":
              !live && person.id === "me" && active.id !== "default"
                ? `color-mix(in srgb, ${active.color} 18%, var(--page))`
                : "var(--accent-soft)",
          } as CSSProperties
        }
        data-component="ShareProfile"
      >
        <div data-testid={"share-top-circle"} aria-hidden={"true"} className="edge-circle top-circle" data-component="ShareProfile"></div>
        {/* The bottom circle means "people are waiting": only while there are pending requests. */}
        {pending ? (
          <div data-testid={"share-bottom-circle"} className="edge-circle bottom-circle" data-component="ShareProfile">
            <button type="button" className="pending-circle-button" onClick={openRequests} data-component="ShareProfile">
              {t("profile.pendingMet", { count: pending })}
            </button>
          </div>
        ) : null}
        <button onClick={onClose} aria-label={t("profile.a11yCloseShare")} aria-description={t("profile.a11yBackTo", { label: backLabel })} className="back-link" data-component="ShareProfile">
          <Icon name={"profileBack"}></Icon>
          <span data-component="ShareProfile">{backLabel}</span>
        </button>
        <div className="share-column" data-component="ShareProfile">
          <div className="qr-block" data-component="ShareProfile">
            <p className="nfc" data-component="ShareProfile">
              {live ? t("profile.scanToConnect") : t("profile.tapNfcOrScan")}
            </p>
            <div className="qr-card" data-component="ShareProfile">
              {qrRef.current ? (
                live ? <button type="button" className="qr-copy" aria-label={t("profile.a11yCopyConnectionLink")} onClick={() => void copy()}>
                  <img src={qrRef.current} alt={t("profile.qrAltLive")} className="qr" data-qr-ms={qrReadyMs.current} />
                </button> : <img src={qrRef.current} alt={t("profile.qrAltDemo")} className="qr" data-component="ShareProfile" />
              ) : (
                <span className="qr-loading" data-component="ShareProfile">{t("profile.preparingQr")}</span>
              )}
            </div>
            {canInvite ? (
              <div className="invite-row" data-component="ShareProfile">
                <button type="button" className="invite-pill" onClick={() => void shareInvite()} disabled={inviteBusy} data-component="ShareProfile">
                  <svg viewBox="0 0 24 24" aria-hidden="true" data-component="ShareProfile"><path d="M12 15V3m0 0L7.5 7.5M12 3l4.5 4.5M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-7" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
                  {t("profile.shareProfileLink")}
                </button>
                <button type="button" className="invite-reset" aria-label={t("profile.copyProfileLink")} title={t("profile.copyProfileLink")} onClick={() => void copyInvite()} disabled={inviteBusy} data-component="ShareProfile">
                  <svg viewBox="0 0 24 24" aria-hidden="true" data-component="ShareProfile"><path d="M9 9h10v10H9zM5 15V5h10" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
                </button>
              </div>
            ) : null}
          </div>
          <div className="portrait-wrap" data-component="ShareProfile">
            {photo ? (
              <img src={photo} alt={displayName} className="portrait" data-component="ShareProfile" />
            ) : (
              <span role="img" aria-label={displayName} className="portrait portrait-icon" data-component="ShareProfile">
                <PersonIcon />
              </span>
            )}
          </div>
          <h1 data-component="ShareProfile">{displayName}</h1>
          {scanNotice ? (
            <div className="scan-notice" role="status" data-testid="scan-notice" data-component="ShareProfile">
              <img src={scanNotice.avatar} alt="" className="scan-notice-photo" data-component="ShareProfile" />
              <div className="scan-notice-text" data-component="ShareProfile">
                <strong data-component="ShareProfile">{t("profile.scanConnected", { name: scanNotice.name })}</strong>
                <p data-component="ShareProfile">{t("profile.scanRemoveNote")}</p>
                <div className="scan-notice-actions" data-component="ShareProfile">
                  <button type="button" className="button outline" disabled={removing} onClick={() => setScanNotice(null)} data-component="ShareProfile">{t("profile.scanKeep")}</button>
                  <button type="button" className="button danger" disabled={removing} onClick={() => void removeScanner()} data-testid="scan-remove-block" data-component="ShareProfile">{removing ? t("profile.scanRemoving") : t("profile.scanRemoveBlock")}</button>
                </div>
              </div>
            </div>
          ) : null}
          <span aria-live={"polite"} className="sr-only" data-component="ShareProfile">
            {!live && person.id === "me" && active.name ? t("profile.sharingProfileNamed", { name: active.name }) : t("profile.sharingProfile")}
          </span>
          {live ? null : (
            <div aria-label={t("profile.a11yContactMethods")} className="contact-methods" data-component="ShareProfile">
              {contactMethods
                .filter((m) => person.id !== "me" || active.channels.includes(m.name))
                .map((method, index) => (
                  <Fragment key={index}>
                    <button
                      aria-label={t("profile.a11yShowMethod", { name: channelLabel(method.name) })}
                      aria-expanded={channelRef.current === method.name}
                      onClick={() => (channelRef.current = channelRef.current === method.name ? "" : method.name)}
                      data-component="ShareProfile"
                    >
                      <img src={method.asset} alt={""} data-component="ShareProfile" />
                    </button>
                  </Fragment>
                ))}
            </div>
          )}
          {channelRef.current ? (
            <p role={"status"} className="channel-value" data-component="ShareProfile">
              {contactMethods.find((m) => m.name === channelRef.current)?.value}
            </p>
          ) : null}
          {live ? null : (
            <button
              title={t("profile.swipePresetsHint")}
              onKeyDown={(e) => {
                if (person.id === "me" && ["ArrowLeft", "ArrowRight"].includes(e.key)) {
                  e.preventDefault();
                  nextPreset(e.key === "ArrowLeft" ? -1 : 1);
                }
              }}
              onClick={() => (settingsRef.current = true)}
              className="select-sharing"
              data-component="ShareProfile"
            >
              {t("profile.selectWhatToShare")}
            </button>
          )}
          <p role={"status"} className="feedback" data-component="ShareProfile">
            {statusRef.current && !settingsRef.current ? statusRef.current : ""}
          </p>
        </div>
      </section>
      {settingsRef.current ? (
        <>
          <Modal
            aria-label={t("profile.selectWhatToShare")}
            onClose={() => (settingsRef.current = false)}
            className={["modal share-settings"].filter(Boolean).join(" ")}
            data-component="ShareProfile"
          >
            <button
              aria-label={t("profile.a11yCloseSharePrefs")}
              onClick={() => (settingsRef.current = false)}
              className={["close"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              ×
            </button>
            <h2 data-component="ShareProfile">{t("profile.selectWhatToShare")}</h2>
            {person.id === "me" ? (
              <>
                <label data-component="ShareProfile">
                  {t("profile.profilePreset")}
                  <select
                    aria-label={t("profile.profilePreset")}
                    value={active.id}
                    onChange={(e) => switchPreset(e.currentTarget.value)}
                    data-component="ShareProfile"
                  >
                    {demo.sharePresets.map((item, index) => (
                      <Fragment key={index}>
                        <option value={item.id} data-component="ShareProfile">
                          {item.name}
                        </option>
                      </Fragment>
                    ))}
                  </select>
                </label>
                <label data-component="ShareProfile">
                  {t("profile.shareThisName")}
                  <input
                    aria-label={t("profile.a11ySharedDisplayName")}
                    onChange={saveDemo}
                    maxLength={40}
                    value={active.displayName}
                    onInput={(event) => {
                      active.displayName = event.currentTarget.value;
                    }}
                    data-component="ShareProfile"
                  />
                </label>
              </>
            ) : null}
            <div
              className={["presets"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              {["Just saying hello", "Keep in touch"].map((value, index) => ( // i18n-ignore: preset ids
                <Fragment key={index}>
                  <button
                    aria-pressed={presetRef.current === value}
                    onClick={() => applyPreset(value)}
                    className={[
                      "button",
                      presetRef.current === value ? "active" : "",
                    ]
                      .filter(Boolean)
                      .join(" ")}
                    data-component="ShareProfile"
                  >
                    {PRESET_LABELS[value] ? t(PRESET_LABELS[value]) : value}
                  </button>
                </Fragment>
              ))}
            </div>
            <div
              className={["channels"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              {channels.map((value, index) => (
                <Fragment key={index}>
                  <label data-component="ShareProfile">
                    <input
                      type={"checkbox"}
                      checked={selectedRef.current.includes(value)}
                      disabled={value === "Public profile"} // i18n-ignore: channel id
                      onChange={() => toggle(value)}
                      data-component="ShareProfile"
                    />
                    {channelLabel(value)}
                  </label>
                </Fragment>
              ))}
            </div>
            <label data-component="ShareProfile">
              {t("profile.profileLinkLabel")}
              <input
                aria-label={t("profile.a11yDemoShareUrl")}
                readOnly={true}
                value={shareUrlRef.current}
                onClick={(e) => e.currentTarget.select()}
                data-component="ShareProfile"
              />
            </label>
            <button
              onClick={copy}
              className={["button primary"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              {t("profile.copyProfileLink")}
            </button>
            <p
              className={["muted"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              {t("profile.shareDemoNote")}
            </p>
            {statusRef.current ? (
              <>
                <p role={"status"} data-component="ShareProfile">
                  {statusRef.current}
                </p>
              </>
            ) : null}
            <button
              onClick={() => (settingsRef.current = false)}
              className={["button"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              {t("common.done")}
            </button>
          </Modal>
        </>
      ) : null}
    </>
  );
}
