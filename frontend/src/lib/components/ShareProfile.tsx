import {
  Fragment,
  useEffect,
  useState,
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
import Icon from "./Icon";
import { sectionHref } from "#lib/navigation";
import QRCode from "qrcode";
import { demo, saveDemo, ui } from "#lib/demo";
import type { Person } from "#lib/types";
import { avatarSrc } from "#lib/media";
import { backend, REAL_BACKEND } from "#lib/backend";
import { connectionQrText } from "#lib/connection-qr";
import { friendlyError } from "#lib/backend/errors";
import PersonIcon from "./PersonIcon";
import { social } from "#lib/social";
import { demoRequests } from "#lib/demo-requests";
import { goto } from "#lib/router";
interface Props {
  person?: Person;
  onClose: () => void;
  /** Where Back returns to (the screen Share was opened from). */
  backLabel?: string;
}
export default function ShareProfile(props: Props) {
  useStore();
  const { person = demo.me, onClose, backLabel = "People" } = props;
  let qrRef = useLocalValue(""),
    shareUrlRef = useLocalValue(""),
    statusRef = useLocalValue(""),
    channelRef = useLocalValue("");
  let settingsRef = useLocalValue(false),
    resetOpenRef = useLocalValue(false),
    inviteRef = useLocalValue<{ url: string; expiresAt: string } | null>(null);
  const [inviteBusy, setInviteBusy] = useState(false);
  let selectedRef = useLocalValue(["Public profile"]),
    presetRef = useLocalValue("Just saying hello");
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
  const invites = backend().invites;
  // Signed-in accounts only: guests and signed-out visitors connect by the QR code alone.
  const canInvite = person.id === "me" && !!invites?.available();
  const pending = person.id === "me" ? (REAL_BACKEND ? social.incoming.length : demoRequests().length) : 0;
  function switchPreset(id: string) {
    demo.activeSharePreset = id;
    selectedRef.current = [
      ...(demo.sharePresets.find((p) => p.id === id)?.channels || [
        "Public profile",
      ]),
    ];
    saveDemo();
    statusRef.current = `Sharing as ${demo.sharePresets.find((p) => p.id === id)?.displayName || displayName}`;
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
  const channels = [
    "Public profile",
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
    const refresh = async () => {
      try {
        const { token, refresh_in_ms, profile_key, username } = await connections.create();
        const url = connectionQrText(token, username ?? "", profile_key);
        const image = await QRCode.toDataURL(url, {
          width: 230, margin: 1, errorCorrectionLevel: "M", color: { dark: "#000000", light: "#ffffff" },
        });
        if (!active) return;
        qrRef.current = image;
        shareUrlRef.current = url;
        statusRef.current = "";
        timer = setTimeout(refresh, Math.max(1000, refresh_in_ms));
      } catch (error) {
        if (!active) return;
        qrRef.current = "";
        shareUrlRef.current = "";
        if ((error as Error).message === "profile_required") {
          onClose();
          return;
        }
        statusRef.current = `${friendlyError(error, "Couldn’t show your QR code.")} Trying again…`;
        timer = setTimeout(refresh, 5000);
      }
    };
    void refresh();
    return () => { active = false; clearTimeout(timer); };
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
        () => (statusRef.current = "QR unavailable. Tap the link to copy it."),
      );
    return () => {
      current = false;
    };
  }, [person.id, active.id, active.displayName, ui.palette]);
  function applyPreset(value: string) {
    presetRef.current = value;
    selectedRef.current =
      value === "Keep in touch"
        ? ["Public profile", "Email"]
        : ["Public profile"];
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
      statusRef.current = "Profile link copied.";
    } catch {
      settingsRef.current = true;
      statusRef.current = "Select and copy the profile link below.";
    }
  }
  function openRequests() {
    onClose();
    void goto(sectionHref("people", { preservePanel: false }));
  }
  async function invite(reset = false) {
    if (!invites) throw new Error("Invite links aren’t available.");
    const link = await invites.link(reset);
    inviteRef.current = link;
    return link;
  }
  /** The share sheet where there is one (phones), else copy: one link for everyone. */
  async function shareInvite() {
    setInviteBusy(true);
    try {
      const { url } = inviteRef.current ?? (await invite());
      const text = `Let’s connect on SocialHub. Open this link to send me a request:`;
      if (typeof navigator.share === "function" && matchMedia("(pointer: coarse)").matches) {
        try {
          await navigator.share({ title: "Connect on SocialHub", text, url });
          return;
        } catch (error) {
          if ((error as DOMException)?.name === "AbortError") return;
        }
      }
      await navigator.clipboard.writeText(url);
      statusRef.current = "Invite link copied. It works for 7 days, for anyone you send it to.";
    } catch (error) {
      statusRef.current = friendlyError(error, "Couldn’t get your invite link. Try again.");
    } finally {
      setInviteBusy(false);
    }
  }
  async function resetInvite() {
    setInviteBusy(true);
    try {
      await invite(true);
      resetOpenRef.current = false;
      statusRef.current = "Invite link reset. The old link no longer works.";
    } catch (error) {
      statusRef.current = friendlyError(error, "Couldn’t reset your invite link. Try again.");
      resetOpenRef.current = false;
    } finally {
      setInviteBusy(false);
    }
  }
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
        aria-label={"Share profile"}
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
              {pending === 1 ? "1 person says you’ve met" : `${pending} people say you’ve met`}
            </button>
          </div>
        ) : null}
        <button onClick={onClose} aria-label={"Close share profile"} aria-description={`Back to ${backLabel}`} className="back-link" data-component="ShareProfile">
          <Icon name={"profileBack"}></Icon>
          <span data-component="ShareProfile">{backLabel}</span>
        </button>
        <div className="share-column" data-component="ShareProfile">
          <div className="qr-block" data-component="ShareProfile">
            <p className="nfc" data-component="ShareProfile">
              {live ? "Scan this code to connect" : "Tap via NFC or scan QR code"}
            </p>
            <div className="qr-card" data-component="ShareProfile">
              {qrRef.current ? (
                live ? <button type="button" className="qr-copy" aria-label="Copy connection link" onClick={() => void copy()}>
                  <img src={qrRef.current} alt="Your SocialHub connection QR code" className="qr" />
                </button> : <img src={qrRef.current} alt="QR code opening the displayed sample SocialHub profile" className="qr" data-component="ShareProfile" />
              ) : (
                <span className="qr-loading" data-component="ShareProfile">Preparing QR code…</span>
              )}
            </div>
            {canInvite ? (
              <div className="invite-row" data-component="ShareProfile">
                <button type="button" className="invite-pill" onClick={() => void shareInvite()} disabled={inviteBusy} data-component="ShareProfile">
                  <svg viewBox="0 0 24 24" aria-hidden="true" data-component="ShareProfile"><path d="M12 15V3m0 0L7.5 7.5M12 3l4.5 4.5M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-7" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
                  Share invite link
                </button>
                <button type="button" className="invite-reset" aria-label="Reset invite link" title="Reset invite link" onClick={() => (resetOpenRef.current = true)} data-component="ShareProfile">
                  <svg viewBox="0 0 24 24" aria-hidden="true" data-component="ShareProfile"><path d="M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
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
          <span aria-live={"polite"} className="sr-only" data-component="ShareProfile">
            {!live && person.id === "me" ? active.name : ""} sharing profile
          </span>
          {live ? null : (
            <div aria-label={"Contact methods"} className="contact-methods" data-component="ShareProfile">
              {contactMethods
                .filter((m) => person.id !== "me" || active.channels.includes(m.name))
                .map((method, index) => (
                  <Fragment key={index}>
                    <button
                      aria-label={`Show ${method.name}`}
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
              title={"Swipe left or right to switch saved profiles"}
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
              Select what to share
            </button>
          )}
          <p role={"status"} className="feedback" data-component="ShareProfile">
            {statusRef.current && !settingsRef.current ? statusRef.current : ""}
          </p>
        </div>
      </section>
      {resetOpenRef.current ? (
        <Modal aria-label={"Reset invite link"} onClose={() => (resetOpenRef.current = false)} className="modal invite-reset-sheet" data-component="ShareProfile">
          <h2 data-component="ShareProfile">Reset your invite link?</h2>
          <p data-component="ShareProfile">
            The link you shared stops working right away. Requests people already sent stay in People.
            {inviteRef.current ? ` Your current link works until ${new Date(inviteRef.current.expiresAt).toLocaleDateString()}.` : " Links work for 7 days."}
          </p>
          <button type="button" className="button primary" disabled={inviteBusy} onClick={() => void resetInvite()} data-component="ShareProfile">Reset link</button>
          <button type="button" className="button outline" onClick={() => (resetOpenRef.current = false)} data-component="ShareProfile">Cancel</button>
        </Modal>
      ) : null}
      {settingsRef.current ? (
        <>
          <Modal
            aria-label={"Select what to share"}
            onClose={() => (settingsRef.current = false)}
            className={["modal share-settings"].filter(Boolean).join(" ")}
            data-component="ShareProfile"
          >
            <button
              aria-label={"Close sharing preferences"}
              onClick={() => (settingsRef.current = false)}
              className={["close"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              ×
            </button>
            <h2 data-component="ShareProfile">Select what to share</h2>
            {person.id === "me" ? (
              <>
                <label data-component="ShareProfile">
                  Profile preset
                  <select
                    aria-label={"Profile preset"}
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
                  Share this name
                  <input
                    aria-label={"Shared display name"}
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
              {["Just saying hello", "Keep in touch"].map((value, index) => (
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
                    {value}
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
                      disabled={value === "Public profile"}
                      onChange={() => toggle(value)}
                      data-component="ShareProfile"
                    />
                    {value}
                  </label>
                </Fragment>
              ))}
            </div>
            <label data-component="ShareProfile">
              Profile link
              <input
                aria-label={"Demo share URL"}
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
              Copy profile link
            </button>
            <p
              className={["muted"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              Sharing preferences are a local demo. Scanning opens the profile;
              a connection still needs acceptance.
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
              Done
            </button>
          </Modal>
        </>
      ) : null}
    </>
  );
}
