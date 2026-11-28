import {
  Fragment,
  useEffect,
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
import { localProfile } from "#lib/local-profile";
import { connectionQrText } from "#lib/connection-qr";
import { friendlyError } from "#lib/backend/errors";
import PersonIcon from "./PersonIcon";
interface Props {
  person?: Person;
  onClose: () => void;
}
export default function ShareProfile(props: Props) {
  useStore();
  const { person = demo.me, onClose } = props;
  let qrRef = useLocalValue(""),
    shareUrlRef = useLocalValue(""),
    statusRef = useLocalValue(""),
    channelRef = useLocalValue("");
  let settingsRef = useLocalValue(false),
    requestOpenRef = useLocalValue(false),
    requestVisible = !demo.dismissedMeetingRequests.includes("jonas");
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
  let displayName = live
    ? person.name
    : person.id === "me" ? active.displayName : person.name.split(" ")[0];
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
  const requester = demo.people.find((p) => p.id === "jonas")!;
  useEffect(() => {
    if (person.id === "me") selectedRef.current = [...active.channels];
  }, []);
  useEffect(() => {
    if (!connections) return;
    let active = true;
    let timer: ReturnType<typeof setTimeout>;
    const refresh = async () => {
      try {
        const { token, refresh_in_ms, profile_key } = await connections.create();
        const image = await QRCode.toDataURL(connectionQrText(token, localProfile.username, profile_key), {
          width: 230, margin: 1, errorCorrectionLevel: "M", color: { dark: "#000000", light: "#ffffff" },
        });
        if (!active) return;
        qrRef.current = image;
        statusRef.current = "";
        timer = setTimeout(refresh, Math.max(1000, refresh_in_ms));
      } catch (error) {
        if (!active) return;
        qrRef.current = "";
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
  function accept() {
    requester.connected = true;
    requester.following = true;
    delete demo.meetingRequests[requester.id];
    saveDemo();
    requestOpenRef.current = false;
    demo.dismissedMeetingRequests.push(requester.id);
    saveDemo();
    statusRef.current = "Connection accepted.";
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
          if (person.id === "me" && Math.abs(dx) > 60 && Math.abs(dy) < 45)
            nextPreset(dx < 0 ? 1 : -1);
        }}
        aria-label={"Share profile"}
        data-node-id={"3:513"}
        className={["share-profile"].filter(Boolean).join(" ")}
        style={
          {
            "--preset-surface":
              person.id === "me" && active.id !== "default"
                ? `color-mix(in srgb, ${active.color} 18%, var(--page))`
                : "var(--accent-soft)",
          } as CSSProperties
        }
        data-component="ShareProfile"
      >
        <div
          data-testid={"share-top-circle"}
          aria-hidden={"true"}
          className={["edge-circle top-circle"].filter(Boolean).join(" ")}
          data-component="ShareProfile"
        ></div>
        <div
          data-testid={"share-bottom-circle"}
          aria-hidden={"true"}
          className={["edge-circle bottom-circle"].filter(Boolean).join(" ")}
          data-component="ShareProfile"
        ></div>
        <button
          onClick={onClose}
          aria-label={"Close share profile"}
          className={["back-link"].filter(Boolean).join(" ")}
          data-component="ShareProfile"
        >
          <Icon name={"profileBack"}></Icon>
          <span data-component="ShareProfile">People</span>
        </button>
        <div
          className={["qr-block"].filter(Boolean).join(" ")}
          data-component="ShareProfile"
        >
          <p
            className={["nfc"].filter(Boolean).join(" ")}
            data-component="ShareProfile"
          >
            {live ? "Scan this code to connect" : "Tap via NFC or scan QR code"}
          </p>
          <div
            className={["qr-card"].filter(Boolean).join(" ")}
            data-component="ShareProfile"
          >
            {qrRef.current ? (
              <>
                <img
                  src={qrRef.current}
                  alt={live ? "Your SocialHub connection QR code" : "QR code opening the displayed sample SocialHub profile"}
                  className={["qr"].filter(Boolean).join(" ")}
                  data-component="ShareProfile"
                />
              </>
            ) : (
              <>
                {" "}
                <span
                  className={["qr-loading"].filter(Boolean).join(" ")}
                  data-component="ShareProfile"
                >
                  Preparing QR code…
                </span>
              </>
            )}
          </div>
          {live ? (
            <p className="profile-link" data-component="ShareProfile">
              {person.handle ? `socialhub / ${person.handle}` : "socialhub"}
            </p>
          ) : (
            <button
              aria-label={"Copy profile link"}
              onClick={copy}
              className={["profile-link"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              socialhub / @{person.handle}
            </button>
          )}
        </div>
        <div
          className={["portrait-wrap"].filter(Boolean).join(" ")}
          data-component="ShareProfile"
        >
          {person.avatar ? (
            <img
              src={avatarSrc(person)}
              alt={person.name}
              className={["portrait"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            />
          ) : (
            <span role="img" aria-label={person.name} className="portrait portrait-icon" data-component="ShareProfile">
              <PersonIcon />
            </span>
          )}
          {live ? null : (
            <span
              aria-label={"Verified profile"}
              className={["verified"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              ✓
            </span>
          )}
        </div>
        <h1 data-component="ShareProfile">{displayName}</h1>
        <span
          aria-live={"polite"}
          className={["sr-only"].filter(Boolean).join(" ")}
          data-component="ShareProfile"
        >
          {person.id === "me" ? active.name : ""} sharing profile
        </span>
        <div
          aria-label={"Contact methods"}
          className={["contact-methods"].filter(Boolean).join(" ")}
          data-component="ShareProfile"
        >
          {contactMethods
            .filter(() => !live)
            .filter(
              (m) => person.id !== "me" || active.channels.includes(m.name),
            )
            .map((method, index) => (
              <Fragment key={index}>
                <button
                  aria-label={`Show ${method.name}`}
                  aria-expanded={channelRef.current === method.name}
                  onClick={() =>
                    (channelRef.current =
                      channelRef.current === method.name ? "" : method.name)
                  }
                  data-component="ShareProfile"
                >
                  <img
                    src={method.asset}
                    alt={""}
                    data-component="ShareProfile"
                  />
                </button>
              </Fragment>
            ))}
        </div>
        {channelRef.current ? (
          <>
            <p
              role={"status"}
              className={["channel-value"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              {contactMethods.find((m) => m.name === channelRef.current)?.value}
            </p>
          </>
        ) : null}
        {live ? null : <button
          title={"Swipe left or right to switch saved profiles"}
          onKeyDown={(e) => {
            if (
              person.id === "me" &&
              ["ArrowLeft", "ArrowRight"].includes(e.key)
            ) {
              e.preventDefault();
              nextPreset(e.key === "ArrowLeft" ? -1 : 1);
            }
          }}
          onClick={() => (settingsRef.current = true)}
          className={["select-sharing"].filter(Boolean).join(" ")}
          data-component="ShareProfile"
        >
          Select what to share
        </button>}
        {statusRef.current && !settingsRef.current ? (
          <>
            <p
              role={"status"}
              className={["feedback"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              {statusRef.current}
            </p>
          </>
        ) : null}
        {requestVisible && !live ? (
          <>
            <button
              aria-label={`${requester.name.split(" ")[0]} says you have met. Respond to request`}
              onClick={() => (requestOpenRef.current = true)}
              onTouchStart={(e) =>
                (gestures.current.touchY = e.changedTouches[0].clientY)
              }
              onTouchEnd={(e) => {
                if (gestures.current.touchY - e.changedTouches[0].clientY > 35)
                  requestOpenRef.current = true;
              }}
              className={["meeting-request"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              <img
                src={avatarSrc(requester)}
                alt={""}
                data-component="ShareProfile"
              />
              <span data-component="ShareProfile">
                <strong data-component="ShareProfile">
                  {requester.name.split(" ")[0]} says you have met
                </strong>
                <small data-component="ShareProfile">
                  Tap or swipe up to respond
                </small>
              </span>
            </button>
          </>
        ) : null}
      </section>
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
      {requestOpenRef.current ? (
        <>
          <Modal
            aria-label={"Respond to meeting request"}
            onClose={() => (requestOpenRef.current = false)}
            className={["modal request-sheet"].filter(Boolean).join(" ")}
            data-component="ShareProfile"
          >
            <button
              aria-label={"Close meeting request"}
              onClick={() => (requestOpenRef.current = false)}
              className={["close"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              ×
            </button>
            <img
              src={avatarSrc(requester)}
              alt={""}
              className={["request-portrait"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            />
            <h2 data-component="ShareProfile">
              {requester.name.split(" ")[0]} says you have met
            </h2>
            <p data-component="ShareProfile">
              “We met at the repair café. It was lovely talking about your
              project!”
            </p>
            <button
              onClick={accept}
              className={["button primary"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              Accept connection
            </button>
            <button
              onClick={() => {
                demo.dismissedMeetingRequests.push(requester.id);
                saveDemo();
                requestOpenRef.current = false;
              }}
              className={["button outline"].filter(Boolean).join(" ")}
              data-component="ShareProfile"
            >
              Decline
            </button>
          </Modal>
        </>
      ) : null}
    </>
  );
}
