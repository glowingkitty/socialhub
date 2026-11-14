import {
  Fragment,
  useEffect,
  useLayoutEffect,
  useRef,
  type ReactNode,
  type FormEvent,
} from "react";
import { useStore } from "#lib/store";
import { useAction } from "#lib/react-utils";
import Modal from "#lib/Modal";
import {
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "./page-state";
import "./AddContactPage.css";
import Icon from "#lib/components/Icon";
import { sectionHref, currentSection } from "#lib/navigation";
import { goto } from "#lib/router";
import { demo, saveDemo, notify, startChat } from "#lib/demo";
import type { Person } from "#lib/types";
import ContactForm from "#lib/components/ContactForm";
import ProfileCard from "#lib/components/ProfileCard";
import SocialContactDetail from "#lib/components/SocialContactDetail";
interface Props {
  initialView?: "scan" | "manual" | "social";
}

export default function AddContactPage({ initialView = "scan" }: Props) {
  useStore();

  const state = useMutableState(() => ({
    mode: untrack(() => initialView) as
      "scan" | "manual" | "confirm" | "saved" | "social",
    importOpen: false,
    query: "",
    message: "",
    savedName: "",
    requestSaved: false,
    candidate: null as Person | null,
    cameraActive: false,
    cameraStarting: false,
  }));
  const refs = useRef({
    video: undefined as HTMLVideoElement | undefined,
    destroyed: false as any,
    stream: null as MediaStream | null,
    timer: undefined as ReturnType<typeof setInterval> | undefined,
    touchY: 0 as any,
  }).current;
  const socialPerson =
    demo.people.find((person) => person.id === "marco") ?? demo.people[0];

  function importSample() {
    stopCamera();
    const notes =
      "Source: sample social-contact QR (local demo)\nHome city: Berlin\nMet at: xHain Hack & makespace\nSignal: marco.demo\nInstagram: marco.makes.demo";
    if (
      !demo.contacts.some(
        (contact) =>
          contact.name === socialPerson.name && contact.notes === notes,
      )
    ) {
      demo.contacts.unshift({
        id: crypto.randomUUID(),
        name: socialPerson.name,
        email: "",
        phone: "+49 30 5550 0182",
        notes,
      });
      saveDemo();
    }
    state.importOpen = false;
    state.mode = "social";
    notify("Sample contact imported in this browser.");
  }

  function messageSocial() {
    startChat(socialPerson);
    goto(sectionHref("chats", { query: { chat: socialPerson.id } }));
  }

  let matches = state.query.trim()
    ? demo.people.filter((person) =>
        `${person.name} ${person.handle}`
          .toLowerCase()
          .includes(state.query.trim().replace(/^@/, "").toLowerCase()),
      )
    : [];

  function stopCamera() {
    if (refs.timer) clearInterval(refs.timer);
    refs.stream?.getTracks().forEach((track) => track.stop());
    refs.stream = null;
    state.cameraActive = false;
    state.cameraStarting = false;
  }

  useUnmount(() => {
    refs.destroyed = true;
    stopCamera();
  });

  function select(person: Person) {
    stopCamera();
    state.candidate = person;
    state.mode = "confirm";
    state.message = "";
  }

  function manual() {
    stopCamera();
    state.mode = "manual";
    state.message = "";
  }

  function save(contact: {
    name: string;
    email: string;
    phone: string;
    notes: string;
  }) {
    state.requestSaved = false;
    demo.contacts.unshift({ id: crypto.randomUUID(), ...contact });
    saveDemo();
    state.savedName = contact.name;
    state.mode = "saved";
    notify("Contact saved in this browser.");
  }

  function confirm() {
    if (!state.candidate) return;
    demo.meetingRequests[state.candidate.id] =
      "Opened from a sample QR or contact search";
    saveDemo();
    state.savedName = state.candidate.name;
    state.requestSaved = true;
    state.mode = "saved";
    notify("Connection request sent in this demo.");
  }

  async function startCamera() {
    state.message = "";
    if (!navigator.mediaDevices?.getUserMedia) {
      state.message =
        "Camera access is unavailable here. Try the example QR or search for a person below.";
      return;
    }
    interface Detector {
      detect: (source: HTMLVideoElement) => Promise<
        {
          rawValue: string;
        }[]
      >;
    }
    const DetectorClass = (
      window as unknown as {
        BarcodeDetector?: new (options: { formats: string[] }) => Detector;
      }
    ).BarcodeDetector;
    if (!DetectorClass) {
      state.message =
        "This browser does not support QR scanning. Try the example QR, or find someone by name below.";
      return;
    }
    state.cameraStarting = true;
    try {
      const detector = new DetectorClass({ formats: ["qr_code"] });
      refs.stream = await navigator.mediaDevices.getUserMedia({
        video: { facingMode: "environment" },
        audio: false,
      });
      if (refs.destroyed || state.mode !== "scan") {
        stopCamera();
        return;
      }
      state.cameraActive = true;
      state.cameraStarting = false;
      if (refs.video) {
        refs.video.srcObject = refs.stream;
        await refs.video.play();
      }
      let detecting = false;
      refs.timer = setInterval(async () => {
        if (detecting || !refs.video || refs.video.readyState < 2) return;
        detecting = true;
        try {
          const codes = await detector.detect(refs.video);
          if (codes.length) {
            const url = new URL(codes[0].rawValue, window.location.origin);
            const person =
              url.origin === window.location.origin &&
              (url.pathname === "/people" ||
                (url.pathname === "/" && currentSection(url.hash) === "people"))
                ? demo.people.find(
                    (item) => item.id === url.searchParams.get("person"),
                  )
                : undefined;
            if (person) select(person);
            else
              state.message =
                "This code is not a sample profile from this demo. No connection was made.";
          }
        } catch {
          state.message =
            "The code could not be read. Hold steady or use the example below.";
        } finally {
          detecting = false;
        }
      }, 700);
    } catch {
      stopCamera();
      state.message =
        "Camera access was not available. You can still try the example QR, search, or add a contact manually.";
    }
  }

  return (
    <>
      <div
        className={["sc-addcontactpage", "add-page"].filter(Boolean).join(" ")}
      >
        <aside
          aria-label={"People nearby"}
          className={["sc-addcontactpage", "contact-people"]
            .filter(Boolean)
            .join(" ")}
        >
          <h2 className={["sc-addcontactpage"].filter(Boolean).join(" ")}>
            {"People nearby"}
            <br className={["sc-addcontactpage"].filter(Boolean).join(" ")} />
            {"in Berlin"}
          </h2>
          <div
            className={["sc-addcontactpage", "contact-people-grid"]
              .filter(Boolean)
              .join(" ")}
          >
            {demo.people.map((person, __index) => (
              <Fragment key={__index}>
                <ProfileCard
                  person={person}
                  onOpen={() =>
                    goto(
                      sectionHref("people", {
                        query: {
                          person: person.id,
                          panel: `profile:${person.id}`,
                        },
                      }),
                    )
                  }
                ></ProfileCard>
              </Fragment>
            ))}
          </div>
        </aside>
        <div
          data-testid={"contact-desktop-panel"}
          className={["sc-addcontactpage", "contact-panel"]
            .filter(Boolean)
            .join(" ")}
        >
          <a
            href={sectionHref("people")}
            className={["sc-addcontactpage", "desktop-back"]
              .filter(Boolean)
              .join(" ")}
          >
            <Icon name={"profileBack"}></Icon>
            {"People"}
          </a>
          {state.mode === "social" ? (
            <>
              <SocialContactDetail
                person={socialPerson}
                onBack={() => (state.mode = "scan")}
                onMessage={messageSocial}
              ></SocialContactDetail>
            </>
          ) : (
            <>
              {state.mode === "manual" ? (
                <>
                  <ContactForm
                    onSave={save}
                    onCancel={() => (state.mode = "scan")}
                  ></ContactForm>
                </>
              ) : (
                <>
                  {state.mode === "confirm" && state.candidate ? (
                    <>
                      <section
                        aria-labelledby={"confirm-title"}
                        className={["sc-addcontactpage", "confirmation"]
                          .filter(Boolean)
                          .join(" ")}
                      >
                        <button
                          onClick={() => {
                            state.mode = "scan";
                            state.candidate = null;
                          }}
                          className={["sc-addcontactpage", "back"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"← Back to scan"}
                        </button>
                        <span
                          className={["sc-addcontactpage", "eyebrow"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"A FAMILIAR FACE?"}
                        </span>
                        <img
                          src={state.candidate.avatar}
                          alt={state.candidate.name}
                          className={["sc-addcontactpage", "person-image"]
                            .filter(Boolean)
                            .join(" ")}
                        />
                        <h1
                          id={"confirm-title"}
                          className={["sc-addcontactpage"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"You found "}
                          {state.candidate.name.split(" ")[0]}
                          {"."}
                        </h1>
                        <p
                          className={["sc-addcontactpage", "handle"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"@"}
                          {state.candidate.handle}
                          {" · "}
                          {state.candidate.location}
                        </p>
                        <p
                          className={["sc-addcontactpage", "tagline"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {state.candidate.tagline}
                        </p>
                        <div
                          className={["sc-addcontactpage", "consent-note"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          <h2
                            className={["sc-addcontactpage"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {"Make the connection yours."}
                          </h2>
                          <p
                            className={["sc-addcontactpage"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {
                              "A scan only opens a profile. Send a request if you’d like to connect in this browser demo. They must accept before personal details are shared. No private contact details are shared."
                            }
                          </p>
                        </div>
                        <button
                          onClick={confirm}
                          className={["sc-addcontactpage", "primary-action"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"Send connection request "}
                          <span
                            aria-hidden={"true"}
                            className={["sc-addcontactpage"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {"↗"}
                          </span>
                        </button>
                        <button
                          onClick={() => {
                            state.mode = "scan";
                            state.candidate = null;
                          }}
                          className={["sc-addcontactpage", "secondary-action"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"Not now"}
                        </button>
                        <a
                          href={sectionHref("people", {
                            query: {
                              person: state.candidate.id,
                              panel: `profile:${state.candidate.id}`,
                            },
                          })}
                          className={["sc-addcontactpage", "view-link"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"View sample profile"}
                        </a>
                      </section>
                    </>
                  ) : (
                    <>
                      {state.mode === "saved" ? (
                        <>
                          <section
                            aria-labelledby={"saved-title"}
                            className={["sc-addcontactpage", "saved"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            <span
                              aria-hidden={"true"}
                              className={["sc-addcontactpage", "success-mark"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {"✓"}
                            </span>
                            <span
                              className={["sc-addcontactpage", "eyebrow"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {"ONE MORE CONNECTION"}
                            </span>
                            <h1
                              id={"saved-title"}
                              className={["sc-addcontactpage"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {state.requestSaved ? (
                                <>{"Connection request sent."}</>
                              ) : (
                                <>
                                  {"Nice to meet you,"}
                                  <br
                                    className={["sc-addcontactpage"]
                                      .filter(Boolean)
                                      .join(" ")}
                                  />
                                  {state.savedName.split(" ")[0]}
                                  {"."}
                                </>
                              )}
                            </h1>
                            <p
                              className={["sc-addcontactpage"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {state.requestSaved ? (
                                <>
                                  {"Waiting for "}
                                  {state.savedName.split(" ")[0]}
                                  {
                                    " to accept. Personal details stay private until then."
                                  }
                                </>
                              ) : (
                                <>
                                  {state.savedName}
                                  {" is saved in this browser."}
                                  <br
                                    className={["sc-addcontactpage"]
                                      .filter(Boolean)
                                      .join(" ")}
                                  />
                                  {"Here’s to picking up the conversation."}
                                </>
                              )}
                            </p>
                            <a
                              href={sectionHref("people")}
                              className={["sc-addcontactpage", "primary-action"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {"Back to people "}
                              <span
                                aria-hidden={"true"}
                                className={["sc-addcontactpage"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {"↗"}
                              </span>
                            </a>
                            <button
                              onClick={() => {
                                state.mode = "scan";
                                state.query = "";
                                state.candidate = null;
                              }}
                              className={[
                                "sc-addcontactpage",
                                "secondary-action",
                              ]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {"Add another contact"}
                            </button>
                            <small
                              className={["sc-addcontactpage"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {"Demo only · Nothing was sent to a server."}
                            </small>
                          </section>
                        </>
                      ) : (
                        <>
                          <section
                            aria-labelledby={"scan-title"}
                            className={["sc-addcontactpage", "scanner"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            <div
                              aria-hidden={"true"}
                              className={["sc-addcontactpage", "scan-circle"]
                                .filter(Boolean)
                                .join(" ")}
                            ></div>
                            <a
                              href={sectionHref("people")}
                              aria-label={"Close add contact"}
                              className={["sc-addcontactpage", "close"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {"Close"}
                            </a>
                            <h1
                              id={"scan-title"}
                              className={["sc-addcontactpage"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              <span
                                className={["sc-addcontactpage", "phone-title"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {"Tap via NFC or scan QR code"}
                              </span>
                              <button
                                onClick={startCamera}
                                className={["sc-addcontactpage", "desktop-scan"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {"Click to scan QR code"}
                              </button>
                            </h1>
                            <div
                              className={[
                                "sc-addcontactpage",
                                "viewfinder",
                                state.cameraActive ? "live" : "",
                              ]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              <video
                                autoPlay
                                playsInline
                                muted
                                aria-label={"Live camera QR preview"}
                                hidden={!state.cameraActive}
                                className={["sc-addcontactpage"]
                                  .filter(Boolean)
                                  .join(" ")}
                                ref={(node) => {
                                  refs.video = node ?? undefined;
                                }}
                              ></video>
                              {!state.cameraActive ? (
                                <>
                                  <span
                                    className={[
                                      "sc-addcontactpage",
                                      "scan-corner top-left",
                                    ]
                                      .filter(Boolean)
                                      .join(" ")}
                                  ></span>
                                  <span
                                    className={[
                                      "sc-addcontactpage",
                                      "scan-corner top-right",
                                    ]
                                      .filter(Boolean)
                                      .join(" ")}
                                  ></span>
                                  <span
                                    className={[
                                      "sc-addcontactpage",
                                      "scan-corner bottom-left",
                                    ]
                                      .filter(Boolean)
                                      .join(" ")}
                                  ></span>
                                  <span
                                    className={[
                                      "sc-addcontactpage",
                                      "scan-corner bottom-right",
                                    ]
                                      .filter(Boolean)
                                      .join(" ")}
                                  ></span>
                                  <span
                                    className={[
                                      "sc-addcontactpage",
                                      "camera-icon",
                                    ]
                                      .filter(Boolean)
                                      .join(" ")}
                                  >
                                    <Icon name={"camera"}></Icon>
                                  </span>
                                </>
                              ) : null}
                            </div>
                            <div
                              className={["sc-addcontactpage", "camera-actions"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {state.cameraActive ? (
                                <>
                                  <button
                                    onClick={stopCamera}
                                    className={["sc-addcontactpage"]
                                      .filter(Boolean)
                                      .join(" ")}
                                  >
                                    {"Stop camera"}
                                  </button>
                                </>
                              ) : (
                                <>
                                  <button
                                    disabled={state.cameraStarting}
                                    onClick={startCamera}
                                    className={["sc-addcontactpage"]
                                      .filter(Boolean)
                                      .join(" ")}
                                  >
                                    {state.cameraStarting
                                      ? "Opening camera…"
                                      : "Open camera"}
                                  </button>
                                </>
                              )}
                              <button
                                onClick={() => select(demo.people[0])}
                                className={["sc-addcontactpage", "example"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {"Try example QR"}
                              </button>
                            </div>
                            {state.message ? (
                              <>
                                <p
                                  role={"status"}
                                  className={[
                                    "sc-addcontactpage",
                                    "camera-message",
                                  ]
                                    .filter(Boolean)
                                    .join(" ")}
                                >
                                  {state.message}
                                </p>
                              </>
                            ) : null}
                            <p
                              className={[
                                "sc-addcontactpage",
                                "scan-instruction",
                              ]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {"Scan the QR code from SocialHub"}
                              <br
                                className={["sc-addcontactpage"]
                                  .filter(Boolean)
                                  .join(" ")}
                              />
                              {"or from another social app"}
                            </p>
                            <div
                              className={["sc-addcontactpage", "search-area"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              <label
                                className={["sc-addcontactpage"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                <span
                                  className={["sc-addcontactpage", "sr-only"]
                                    .filter(Boolean)
                                    .join(" ")}
                                >
                                  {"Search people or usernames"}
                                </span>
                                <input
                                  placeholder={"Search SocialHub username"}
                                  value={state.query}
                                  onChange={(event) => {
                                    state.query = event.currentTarget.value;
                                  }}
                                  className={["sc-addcontactpage"]
                                    .filter(Boolean)
                                    .join(" ")}
                                />
                              </label>
                              {state.query.trim() ? (
                                <>
                                  <div
                                    aria-label={"People search results"}
                                    className={["sc-addcontactpage", "results"]
                                      .filter(Boolean)
                                      .join(" ")}
                                  >
                                    {matches.length ? (
                                      matches.map((person, __index) => (
                                        <Fragment key={__index}>
                                          <button
                                            onClick={() => select(person)}
                                            className={[
                                              "sc-addcontactpage",
                                              "person-result",
                                            ]
                                              .filter(Boolean)
                                              .join(" ")}
                                          >
                                            <img
                                              src={person.avatar}
                                              alt={""}
                                              className={["sc-addcontactpage"]
                                                .filter(Boolean)
                                                .join(" ")}
                                            />
                                            <span
                                              className={["sc-addcontactpage"]
                                                .filter(Boolean)
                                                .join(" ")}
                                            >
                                              <strong
                                                className={["sc-addcontactpage"]
                                                  .filter(Boolean)
                                                  .join(" ")}
                                              >
                                                {person.name}
                                              </strong>
                                              <small
                                                className={["sc-addcontactpage"]
                                                  .filter(Boolean)
                                                  .join(" ")}
                                              >
                                                {"@"}
                                                {person.handle}
                                                {" · "}
                                                {person.location}
                                              </small>
                                            </span>
                                            <span
                                              aria-hidden={"true"}
                                              className={["sc-addcontactpage"]
                                                .filter(Boolean)
                                                .join(" ")}
                                            >
                                              {"↗"}
                                            </span>
                                          </button>
                                        </Fragment>
                                      ))
                                    ) : (
                                      <>
                                        <p
                                          className={[
                                            "sc-addcontactpage",
                                            "no-results",
                                          ]
                                            .filter(Boolean)
                                            .join(" ")}
                                        >
                                          {
                                            "No sample people match. Enter a contact manually below."
                                          }
                                        </p>
                                      </>
                                    )}
                                  </div>
                                </>
                              ) : null}
                            </div>
                            <details
                              className={["sc-addcontactpage", "scan-help"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              <summary
                                className={["sc-addcontactpage"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {"About scanning in this demo"}
                              </summary>
                              <p
                                className={["sc-addcontactpage"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {
                                  "The example opens a local profile. Camera scanning depends on browser support. NFC and other apps are not connected. Nothing is sent to a server."
                                }
                              </p>
                              <button
                                onClick={() => select(demo.people[0])}
                                className={[
                                  "sc-addcontactpage",
                                  "desktop-sample",
                                ]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {"Try example QR"}
                              </button>
                              <button
                                onClick={() => (state.importOpen = true)}
                                className={[
                                  "sc-addcontactpage",
                                  "social-example",
                                ]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {"Try a social contact QR"}
                              </button>
                            </details>
                            <p
                              className={["sc-addcontactpage", "or"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {"Or"}
                            </p>
                            <div
                              className={["sc-addcontactpage", "manual-entry"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              <button
                                aria-label={"Add a contact manually"}
                                onClick={manual}
                                onTouchStart={(event) =>
                                  (refs.touchY =
                                    event.changedTouches[0].clientY)
                                }
                                onTouchEnd={(event) => {
                                  if (
                                    refs.touchY -
                                      event.changedTouches[0].clientY >
                                    45
                                  )
                                    manual();
                                }}
                                className={["sc-addcontactpage"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                <span
                                  className={[
                                    "sc-addcontactpage",
                                    "phone-title",
                                  ]
                                    .filter(Boolean)
                                    .join(" ")}
                                >
                                  {"Swipe up"}
                                </span>
                                <span
                                  className={[
                                    "sc-addcontactpage",
                                    "desktop-title",
                                  ]
                                    .filter(Boolean)
                                    .join(" ")}
                                >
                                  {"Click"}
                                </span>
                                <strong
                                  className={["sc-addcontactpage"]
                                    .filter(Boolean)
                                    .join(" ")}
                                >
                                  {"To enter a contact"}
                                </strong>
                              </button>
                            </div>
                          </section>
                        </>
                      )}
                    </>
                  )}
                </>
              )}
            </>
          )}
        </div>
      </div>
      {state.importOpen ? (
        <>
          <Modal
            aria-label={"Import sample social contact"}
            onClose={() => (state.importOpen = false)}
            className={["sc-addcontactpage", "modal"].filter(Boolean).join(" ")}
          >
            <h2 className={["sc-addcontactpage"].filter(Boolean).join(" ")}>
              {"Import sample social contact?"}
            </h2>
            <p className={["sc-addcontactpage"].filter(Boolean).join(" ")}>
              {"This fictional QR contains "}
              {socialPerson.name}
              {
                "’s name, sample phone and social handles, home city Berlin, and where you met: xHain Hack & makespace."
              }
            </p>
            <p className={["sc-addcontactpage"].filter(Boolean).join(" ")}>
              {
                "Importing saves these sample details only in this browser. It does not connect an account or send a connection request."
              }
            </p>
            <button
              onClick={importSample}
              className={["sc-addcontactpage", "button primary"]
                .filter(Boolean)
                .join(" ")}
            >
              {"Import sample contact"}
            </button>
            <button
              onClick={() => (state.importOpen = false)}
              className={["sc-addcontactpage", "button"]
                .filter(Boolean)
                .join(" ")}
            >
              {"Cancel import"}
            </button>
          </Modal>
        </>
      ) : null}
    </>
  );
}
