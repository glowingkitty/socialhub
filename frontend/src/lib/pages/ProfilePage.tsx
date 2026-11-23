import { draftFromContact } from "#lib/demo";
import { backend, REAL_BACKEND } from "#lib/backend";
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
import "./ProfilePage.css";
import Icon from "#lib/components/Icon";
import { sectionHref } from "#lib/navigation";
import { openPanel } from "#lib/panels";
import { usePage } from "#lib/router";
import PublicProfileBanner from "#lib/components/PublicProfileBanner";
import ProjectCard from "#lib/components/ProjectCard";
import { goto } from "#lib/router";
import { demo, personById, saveDemo, startChat, notify } from "#lib/demo";
import ProfileHeader, { type Relation } from "#lib/components/ProfileHeader";
import PostCard from "#lib/components/PostCard";
import ProfileCard from "#lib/components/ProfileCard";
import GatheringCard from "#lib/components/GatheringCard";
import HomeAddressInput from "#lib/components/HomeAddressInput";
import ProfileCards from "#lib/components/ProfileCards";
import { contactDisplayName } from "#lib/demo";
import { reducedMotion } from "#lib/motion";
import { browserInviteEnvironment, inviteTarget, sendInvite, messageTarget } from "#lib/invite";
import type { HomeAddress, SavedContact } from "#lib/types";
import { avatarSrc, pictureSrc } from "#lib/media";
interface Props {
  personId?: string;
  /** A manually saved contact: same profile, About me first, invite states elsewhere. */
  contact?: SavedContact;
  onEdit?: () => void;
  onDelete?: () => void;
  onBack?: () => void;
  panel?: boolean;
  publicView?: boolean;
  initialTab?: string;
  backLabel?: string;
}

/** One tab bar for every profile; saved contacts start on About me. */
const PERSON_TABS = ["Posts", "About me", "We both have met", "Events", "Projects"];
const CONTACT_TABS = ["About me", "Posts", "We both have met", "Events", "Projects"];

export default function ProfilePage({
  personId = "me",
  contact,
  onEdit,
  onDelete,
  onBack,
  panel = false,
  publicView = false,
  initialTab = "",
  backLabel = "People",
}: Props) {
  useStore();
  const page = usePage();
  const state = useMutableState(() => ({
    tab: "Posts",
    projectId: "",
    signup: false,
    signupName: "",
    signupEmail: "",
    contactChannel: "",
    editing: false,
    draftName: "",
    draftAbout: "",
    draftAddress: null as HomeAddress | null,
    // Close-friend changes re-render (a preview's contact is a plain object).
    closeFriendTick: 0,
    closeFriendNote: "",
  }));
  const metHere = useRef<HTMLElement>(null);
  const scrollToMet = useRef(false);
  const refs = useRef({}).current;
  let person = personById(personId),
    own = personId === "me";

  let publicProfile =
    publicView ||
    page.url.searchParams.get("view") === "public" ||
    page.url.searchParams.get("preset") === "public";

  let displayPerson =
    personId === "me" && page.url.searchParams.get("name")
      ? { ...person, name: page.url.searchParams.get("name")!.slice(0, 80) }
      : person;

  let activeProject = demo.projects.find((p) => p.id === state.projectId);

  let profileProjects = demo.projects.filter((p) =>
    p.memberIds.includes(personId),
  );

  const tabKey = contact ? `contact:${contact.id}` : personId;
  const tabs = contact ? CONTACT_TABS : PERSON_TABS;
  useEffect(() => {
    state.tab = initialTab || demo.profileTabs[tabKey] || tabs[0];
  }, [initialTab, tabKey, demo.profileTabs[tabKey]]);

  function selectTab(value: string) {
    state.tab = value;
    demo.profileTabs[tabKey] = value;
    saveDemo();
  }

  // "You met at …": open About me (if needed), then scroll smoothly to We met here.
  function showMetHere() {
    scrollToMet.current = true;
    if (state.tab !== "About me") selectTab("About me");
    else revealMetHere();
  }
  function revealMetHere() {
    const card = metHere.current;
    if (!scrollToMet.current || !card) return;
    scrollToMet.current = false;
    card.scrollIntoView({ behavior: reducedMotion() ? "auto" : "smooth", block: "start" });
    card.focus({ preventScroll: true });
  }
  useLayoutEffect(revealMetHere, [state.tab]);

  function demoSignup(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!state.signupName.trim() || !state.signupEmail.includes("@")) return;
    demo.me.name = state.signupName.trim();
    demo.me.contacts = { ...demo.me.contacts, email: state.signupEmail.trim() };
    saveDemo();
    state.signup = false;
    goto(sectionHref("profile"));
    notify("Your browser-local demo profile is ready.");
  }

  let requestSent = !!demo.meetingRequests[personId];

  let personPosts = demo.posts.filter(
    (p) =>
      p.authorId === person.id &&
      (p.audience === "public" || own || person.connected) &&
      (!publicProfile || p.audience === "public"),
  );

  let personEvents = demo.events.filter(
    (e) => e.attendees.includes(person.id) || (own && e.going),
  );

  function follow() {
    const remote = backend().follow;
    if (remote && person.id.startsWith("acct:")) {
      void remote(person.id, !person.following).catch((error: Error) => notify(error.message));
      return;
    }
    person.following = !person.following;
    saveDemo();
  }

  function message() {
    // A saved contact without SocialHub: open their messenger directly (Signal →
    // WhatsApp → Telegram → Instagram, then other links, then SMS).
    if (contact) {
      const target = messageTarget(contact);
      if (target) browserInviteEnvironment(notify).open(target.href);
      else notify("No messenger or phone number saved for this contact.");
      return;
    }
    function showChat(id: string) {
      if (panel) openPanel({ kind: "chat", id });
      else void goto(sectionHref("chats", { query: { panel: `chat:${id}` } }));
    }
    const chats = backend().chats;
    if (chats && person.id.startsWith("acct:")) {
      void chats.create(person.id).then(showChat, (error: Error) => notify(error.message));
      return;
    }
    startChat(person);
    showChat(demo.selectedChat);
  }

  function edit() {
    state.draftName = person.name;
    state.draftAbout = person.about;
    state.draftAddress = person.homeAddress ? { ...person.homeAddress } : null;
    state.editing = true;
  }

  function saveProfile(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!state.draftName.trim()) return;
    person.name = state.draftName.trim();
    person.about = state.draftAbout.trim();
    if (state.draftAddress) person.homeAddress = JSON.parse(JSON.stringify(state.draftAddress));
    else delete person.homeAddress;
    state.editing = false;
    saveDemo();
    notify("Your demo profile has been updated.");
  }

  /**
   * Met ↔ Close friend (the connection menu). Close friends are shown through the People
   * and Posts sections, not by highlighting. SocialHub close friends also see each
   * other's home address (mutual in the demo).
   */
  function setRelation(relation: Relation) {
    const setClose = backend().setClose;
    if (!contact && setClose && person.id.startsWith("acct:")) {
      void setClose(person.id, relation === "close-friend").catch((error: Error) => notify(error.message));
      return;
    }
    if (contact && backend().mode === "real") {
      void backend().contacts.save({ ...draftFromContact(contact), closeFriend: relation === "close-friend" }, contact.id)
        .catch((error: Error) => notify(error.message));
      return;
    }
    const target = contact ?? person;
    target.closeFriend = relation === "close-friend";
    saveDemo();
    state.closeFriendTick++;
    const first = (contact ? contactDisplayName(contact) : person.name).split(" ")[0];
    state.closeFriendNote = target.closeFriend
      ? `${first} is now a close friend. ${contact ? "" : person.homeAddress ? "Shares their home address with you." : "No home address shared."}`.trim()
      : `${first} is now a person you’ve met.`;
  }

  /** Remove connection (after its confirmation): no longer met, no longer a close friend. */
  function removeConnection() {
    const remote = backend().disconnect;
    if (remote && person.id.startsWith("acct:")) {
      void remote(person.id).catch((error: Error) => notify(error.message));
      return;
    }
    person.connected = false;
    person.closeFriend = false;
    delete demo.meetingRequests[person.id];
    saveDemo();
    state.closeFriendNote = `You’re no longer connected with ${person.name.split(" ")[0]}.`;
  }

  /** "We've met", confirmed in the sheet: they'll be asked to confirm. */
  function sendMeetingRequest() {
    const remote = backend().requestConnection;
    if (remote && person.id.startsWith("acct:")) {
      void remote(person.id).then(() => notify("Connection request sent."), (error: Error) => notify(error.message));
      return;
    }
    demo.meetingRequests[person.id] = "We’ve met";
    saveDemo();
    notify(`Request sent. ${person.name.split(" ")[0]} will be asked to confirm.`);
  }
  function withdrawMeetingRequest() {
    delete demo.meetingRequests[person.id];
    saveDemo();
    notify("Request withdrawn.");
  }

  function invite() {
    if (!contact) return;
    void sendInvite(inviteTarget(contact, contactDisplayName(contact).split(" ")[0]), browserInviteEnvironment(notify));
  }

  return (
    <>
      <div
        className={[
          "sc-profilepage",
          "profile-page",
          panel ? "in-panel" : "",
          publicProfile ? "public-profile" : "",
        ]
          .filter(Boolean)
          .join(" ")}
      >
        {publicProfile ? (
          <>
            <PublicProfileBanner
              onSignup={() => (state.signup = true)}
            ></PublicProfileBanner>
          </>
        ) : null}
        <div
          className={["sc-profilepage", "back-wrap"].filter(Boolean).join(" ")}
        >
          <button
            aria-label={`Back to ${backLabel.toLowerCase()}`}
            onClick={onBack || (() => goto(sectionHref("people")))}
            className={["sc-profilepage", "back"].filter(Boolean).join(" ")}
          >
            <Icon name={"memberBack"}></Icon>
            <span className={["sc-profilepage"].filter(Boolean).join(" ")}>
              {backLabel}
            </span>
          </button>
        </div>
        <ProfileHeader
          person={contact ? undefined : displayPerson}
          contact={contact}
          own={own && !publicProfile && !contact}
          pending={requestSent}
          onFollow={follow}
          onMessage={message}
          onMeet={sendMeetingRequest}
          onWithdraw={withdrawMeetingRequest}
          onRelation={setRelation}
          onRemoveConnection={removeConnection}
          onInvite={invite}
          onEdit={REAL_BACKEND ? undefined : edit}
          onMetAt={showMetHere}
        ></ProfileHeader>
        <p role="status" className="sc-profilepage sr-only">
          {state.closeFriendNote}
        </p>
        <div
          className={["sc-profilepage", "page-content narrow"]
            .filter(Boolean)
            .join(" ")}
        >
          <div
            role={"tablist"}
            aria-label={"Profile sections"}
            className={["sc-profilepage", "tabs", contact ? "contact-tabs" : ""].filter(Boolean).join(" ")}
          >
            {tabs.map((item) => (
              <Fragment key={item}>
                <button
                  role={"tab"}
                  data-tab={item}
                  aria-selected={state.tab === item}
                  onClick={() => selectTab(item)}
                  className={["sc-profilepage"].filter(Boolean).join(" ")}
                >
                  {item}
                </button>
              </Fragment>
            ))}
          </div>
          {contact ? (
            state.tab === "About me" ? (
              <ProfileCards ref={metHere} contact={contact} onEdit={onEdit} onDelete={onDelete} />
            ) : (
              <section className="sc-profilepage panel invite-state" aria-label={`${state.tab}: invite`}>
                <p className="sc-profilepage">
                  Invite {contactDisplayName(contact).split(" ")[0]} to SocialHub to see their posts and the events you both went to
                </p>
                <button type="button" onClick={invite} className="sc-profilepage button primary">
                  Invite
                </button>
              </section>
            )
          ) : state.tab === "Posts" ? (
            <>
              <div
                className={["sc-profilepage", "stack"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {personPosts.map((post, __index) => (
                  <Fragment key={__index}>
                    <PostCard post={post} onAuthor={() => {}}></PostCard>
                  </Fragment>
                ))}
                {!personPosts.length ? (
                  <>
                    <div
                      className={["sc-profilepage", "panel"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      <h2
                        className={["sc-profilepage"].filter(Boolean).join(" ")}
                      >
                        {own
                          ? "Your next story starts here."
                          : `${person.name.split(" ")[0]} hasn’t shared a post yet.`}
                      </h2>
                      <p
                        className={["sc-profilepage", "muted"]
                          .filter(Boolean)
                          .join(" ")}
                      >
                        {own
                          ? "Share a thought, a photo, or an invitation with your community."
                          : "Come back another time, or start a conversation."}
                      </p>
                      {own ? (
                        <>
                          <a
                            href={sectionHref("posts", {
                              query: { compose: "1" },
                            })}
                            className={["sc-profilepage", "button primary"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {"Write a post"}
                          </a>
                        </>
                      ) : null}
                    </div>
                  </>
                ) : null}
              </div>
            </>
          ) : (
            <>
              {state.tab === "About me" ? (
                <>
                  <section
                    className={["sc-profilepage", "panel stack"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    <h2
                      className={["sc-profilepage"].filter(Boolean).join(" ")}
                    >
                      {"A little about "}
                      {own ? "me" : person.name.split(" ")[0]}
                    </h2>
                    <p className={["sc-profilepage"].filter(Boolean).join(" ")}>
                      {person.about}
                    </p>
                    <div
                      className={["sc-profilepage", "row wrap"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {person.interests.map((interest, __index) => (
                        <Fragment key={__index}>
                          <span
                            className={["sc-profilepage", "pill"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {interest}
                          </span>
                        </Fragment>
                      ))}
                    </div>
                    <div
                      className={["sc-profilepage", "divider"]
                        .filter(Boolean)
                        .join(" ")}
                    ></div>
                    <p
                      className={["sc-profilepage", "muted"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {"From "}
                      {person.homeCity ?? person.location}
                      {person.country ? `, ${person.country}` : ""}
                      {" · @"}
                      {person.handle}
                    </p>
                    {(person.connected || own) && !publicProfile ? (
                      <>
                        <div
                          aria-label={"Profile contact methods"}
                          className={["sc-profilepage", "contact-actions"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {["Chat", "Phone", "Signal", "Instagram"].map(
                            (channel, __index) => (
                              <Fragment key={__index}>
                                <button
                                  onClick={() => {
                                    if (channel === "Chat") message();
                                    else
                                      state.contactChannel =
                                        state.contactChannel === channel
                                          ? ""
                                          : channel;
                                  }}
                                  className={["sc-profilepage"]
                                    .filter(Boolean)
                                    .join(" ")}
                                >
                                  {channel}
                                </button>
                              </Fragment>
                            ),
                          )}
                        </div>
                        {state.contactChannel ? (
                          <>
                            <p
                              role={"status"}
                              className={["sc-profilepage"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {state.contactChannel === "Phone"
                                ? "+49 30 5550 1234"
                                : state.contactChannel === "Signal"
                                  ? `@${person.handle}.01`
                                  : `@${person.handle}.makes`}
                            </p>
                          </>
                        ) : null}
                        <p
                          className={["sc-profilepage", "connection-note"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"✓ You have met · Shared contact in this demo"}
                        </p>
                        <p
                          className={["sc-profilepage"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {"Signal · @"}
                          {person.handle}
                          {".01"}
                          <br
                            className={["sc-profilepage"]
                              .filter(Boolean)
                              .join(" ")}
                          />
                          {"Email · "}
                          {person.handle}
                          {"@example.test"}
                        </p>
                      </>
                    ) : (
                      <>
                        {!own ? (
                          <>
                            <p
                              className={["sc-profilepage", "muted"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {
                                "Personal contact details are shared after a meeting request is accepted."
                              }
                            </p>
                          </>
                        ) : null}
                      </>
                    )}
                  </section>
                  {!own && !publicProfile && (person.meetingPlace || (person.closeFriend && person.homeAddress)) ? (
                    <ProfileCards ref={metHere} person={person} />
                  ) : null}
                </>
              ) : (
                <>
                  {state.tab === "We both have met" ? (
                    <>
                      <h2
                        className={["sc-profilepage", "subheading"]
                          .filter(Boolean)
                          .join(" ")}
                      >
                        {"Familiar faces"}
                      </h2>
                      <div
                        className={["sc-profilepage", "mutual-grid"]
                          .filter(Boolean)
                          .join(" ")}
                      >
                        {demo.people
                          .filter((p) => p.connected && p.id !== person.id)
                          .map((mutual, __index) => (
                            <Fragment key={__index}>
                              <ProfileCard
                                person={mutual}
                                onOpen={() =>
                                  panel
                                    ? openPanel({
                                        kind: "profile",
                                        id: mutual.id,
                                      })
                                    : goto(
                                        sectionHref("people", {
                                          query: {
                                            person: mutual.id,
                                            panel: `profile:${mutual.id}`,
                                          },
                                        }),
                                      )
                                }
                              ></ProfileCard>
                            </Fragment>
                          ))}
                      </div>
                    </>
                  ) : (
                    <>
                      {state.tab === "Events" ? (
                        <>
                          <div
                            className={["sc-profilepage", "stack"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {personEvents.map((event, __index) => (
                              <Fragment key={__index}>
                                <GatheringCard
                                  kind={"event"}
                                  item={event}
                                  onOpen={() => {
                                    if (panel)
                                      openPanel({
                                        kind: "event",
                                        id: event.id,
                                      });
                                    else {
                                      demo.selectedEvent = event.id;
                                      goto(
                                        sectionHref("events", {
                                          query: { panel: `event:${event.id}` },
                                        }),
                                      );
                                    }
                                  }}
                                ></GatheringCard>
                              </Fragment>
                            ))}
                            {!personEvents.length ? (
                              <>
                                <p
                                  className={["sc-profilepage", "empty"]
                                    .filter(Boolean)
                                    .join(" ")}
                                >
                                  {"No upcoming events to show."}
                                </p>
                              </>
                            ) : null}
                          </div>
                        </>
                      ) : (
                        <>
                          <div
                            className={["sc-profilepage", "stack"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {profileProjects.map((project, __index) => (
                              <Fragment key={__index}>
                                <ProjectCard
                                  project={project}
                                  onOpen={() => (state.projectId = project.id)}
                                ></ProjectCard>
                              </Fragment>
                            ))}
                            {!profileProjects.length ? (
                              <>
                                <p
                                  className={["sc-profilepage", "empty"]
                                    .filter(Boolean)
                                    .join(" ")}
                                >
                                  {"No shared projects to show yet."}
                                </p>
                              </>
                            ) : null}
                          </div>
                        </>
                      )}
                    </>
                  )}
                </>
              )}
            </>
          )}
        </div>

        {state.editing ? (
          <>
            <Modal
              aria-label={"Edit profile"}
              onClose={() => (state.editing = false)}
              className={["sc-profilepage", "modal"].filter(Boolean).join(" ")}
            >
              <button
                aria-label={"Close edit profile"}
                onClick={() => (state.editing = false)}
                className={["sc-profilepage", "close"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"×"}
              </button>
              <h2 className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {"Edit your profile"}
              </h2>
              <form
                onSubmit={saveProfile}
                className={["sc-profilepage", "form-grid"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <label className={["sc-profilepage"].filter(Boolean).join(" ")}>
                  {"Name"}
                  <input
                    required
                    maxLength={80}
                    value={state.draftName}
                    onChange={(event) => {
                      state.draftName = event.currentTarget.value;
                    }}
                    className={["sc-profilepage"].filter(Boolean).join(" ")}
                  />
                </label>
                <label className={["sc-profilepage"].filter(Boolean).join(" ")}>
                  {"About me"}
                  <textarea
                    aria-label="About me"
                    maxLength={1500}
                    value={state.draftAbout}
                    onChange={(event) => {
                      state.draftAbout = event.currentTarget.value;
                    }}
                    className={["sc-profilepage"].filter(Boolean).join(" ")}
                  ></textarea>
                </label>
                <div className="sc-profilepage own-address">
                  <HomeAddressInput
                    value={state.draftAddress}
                    onChange={(address) => (state.draftAddress = address)}
                    hint="Visible to close friends only"
                  />
                </div>
                <button
                  className={["sc-profilepage", "button primary"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {"Save profile"}
                </button>
              </form>
            </Modal>
          </>
        ) : null}
        {activeProject ? (
          <>
            <Modal
              aria-label={activeProject.title}
              onClose={() => (state.projectId = "")}
              className={["sc-profilepage", "modal project-detail"]
                .filter(Boolean)
                .join(" ")}
            >
              <button
                aria-label={"Close project"}
                onClick={() => (state.projectId = "")}
                className={["sc-profilepage", "close"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"×"}
              </button>
              <img
                src={pictureSrc(`project/${activeProject.id}`, activeProject.image)}
                alt={""}
                className={["sc-profilepage"].filter(Boolean).join(" ")}
              />
              <h2 className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {activeProject.title}
              </h2>
              <p className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {activeProject.description}
              </p>
              <h3 className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {"People making together"}
              </h3>
              <div
                className={["sc-profilepage", "project-members"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {activeProject.memberIds.map((id, __index) => (
                  <Fragment key={__index}>
                    <button
                      onClick={() => {
                        state.projectId = "";
                        if (panel) openPanel({ kind: "profile", id });
                        else
                          goto(
                            sectionHref("people", {
                              query: { panel: `profile:${id}` },
                            }),
                          );
                      }}
                      className={["sc-profilepage"].filter(Boolean).join(" ")}
                    >
                      <img
                        src={avatarSrc(personById(id))}
                        alt={""}
                        className={["sc-profilepage"].filter(Boolean).join(" ")}
                      />
                      {personById(id).name}
                    </button>
                  </Fragment>
                ))}
              </div>
              <button
                onClick={() => {
                  const id = activeProject.spaceId;
                  demo.selectedSpace = id;
                  saveDemo();
                  state.projectId = "";
                  if (panel) openPanel({ kind: "space", id });
                  else
                    goto(
                      sectionHref("spaces", {
                        query: { panel: `space:${id}` },
                      }),
                    );
                }}
                className={["sc-profilepage", "button primary"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Explore the project’s space"}
              </button>
            </Modal>
          </>
        ) : null}
        {state.signup ? (
          <>
            <Modal
              aria-label={"Create a demo profile"}
              onClose={() => (state.signup = false)}
              className={["sc-profilepage", "modal"].filter(Boolean).join(" ")}
            >
              <button
                aria-label={"Close signup"}
                onClick={() => (state.signup = false)}
                className={["sc-profilepage", "close"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"×"}
              </button>
              <h2 className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {"Create a demo profile"}
              </h2>
              <p className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {"Try the app with example data saved in this browser."}
              </p>
              <form
                onSubmit={demoSignup}
                className={["sc-profilepage", "form-grid"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <label className={["sc-profilepage"].filter(Boolean).join(" ")}>
                  {"Name"}
                  <input
                    required
                    maxLength={80}
                    value={state.signupName}
                    onChange={(event) => {
                      state.signupName = event.currentTarget.value;
                    }}
                    className={["sc-profilepage"].filter(Boolean).join(" ")}
                  />
                </label>
                <label className={["sc-profilepage"].filter(Boolean).join(" ")}>
                  {"Email"}
                  <input
                    type={"email"}
                    required
                    placeholder={"you@example.test"}
                    value={state.signupEmail}
                    onChange={(event) => {
                      state.signupEmail = event.currentTarget.value;
                    }}
                    className={["sc-profilepage"].filter(Boolean).join(" ")}
                  />
                </label>
                <button
                  className={["sc-profilepage", "button primary"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {"Create demo profile"}
                </button>
              </form>
            </Modal>
          </>
        ) : null}
      </div>
    </>
  );
}
