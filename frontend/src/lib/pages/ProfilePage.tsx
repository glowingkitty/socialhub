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
import ProfileHeader from "#lib/components/ProfileHeader";
import PostCard from "#lib/components/PostCard";
import ProfileCard from "#lib/components/ProfileCard";
import GatheringCard from "#lib/components/GatheringCard";
import HomeAddressInput from "#lib/components/HomeAddressInput";
import { demoSettings, setVisitAudience, setVisitPaused, visitAudienceOptions } from "#lib/demo-settings";
import ProfileCards from "#lib/components/ProfileCards";
import { contactDisplayName } from "#lib/demo";
import { reducedMotion } from "#lib/motion";
import { browserInviteEnvironment, inviteTarget, sendInvite } from "#lib/invite";
import type { HomeAddress, SavedContact } from "#lib/types";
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
    meeting: false,
    context: "",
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
    person.following = !person.following;
    saveDemo();
  }

  function message() {
    startChat(person);
    if (panel) openPanel({ kind: "chat", id: demo.selectedChat });
    else
      goto(
        sectionHref("chats", { query: { panel: `chat:${demo.selectedChat}` } }),
      );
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
   * Close friends are highlighted (ring + star) in the profile, the People grid and map.
   * SocialHub close friends also see each other's home address (mutual in the demo).
   */
  function toggleCloseFriend() {
    const target = contact ?? person;
    target.closeFriend = !target.closeFriend;
    saveDemo();
    state.closeFriendTick++;
    const first = (contact ? contactDisplayName(contact) : person.name).split(" ")[0];
    state.closeFriendNote = target.closeFriend
      ? `${first} is now a close friend. ${contact ? "Highlighted in People and on the map." : person.homeAddress ? "Shares their home address with you." : "No home address shared."}`
      : `${first} is no longer a close friend.`;
  }

  function invite() {
    if (!contact) return;
    void sendInvite(inviteTarget(contact, contactDisplayName(contact).split(" ")[0]), browserInviteEnvironment(notify));
  }

  function sendRequest(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!state.context.trim()) return;
    demo.meetingRequests[person.id] = state.context.trim();
    state.meeting = false;
    startChat(person);
    const chat = demo.conversations.find((c) => c.id === person.id)!;
    chat.messages.push({
      id: crypto.randomUUID(),
      authorId: "me",
      text: `Hi ${person.name.split(" ")[0]}! We met ${state.context.trim()}`,
      time: "Just now",
    });
    saveDemo();
    notify("Meeting request sent in the demo. Awaiting their acceptance.");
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
          onMeet={() => (state.meeting = true)}
          onEdit={edit}
          onCloseFriend={toggleCloseFriend}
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
        {state.meeting && person.connected ? (
          <>
            <Modal
              aria-label={"Your connection"}
              onClose={() => (state.meeting = false)}
              className={["sc-profilepage", "modal"].filter(Boolean).join(" ")}
            >
              <button
                aria-label={"Close connection details"}
                onClick={() => (state.meeting = false)}
                className={["sc-profilepage", "close"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"×"}
              </button>
              <h2 className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {"You have met "}
                {person.name.split(" ")[0]}
              </h2>
              <p className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {"Your connection is confirmed in this demo."}
              </p>
              <button
                onClick={() => {
                  state.meeting = false;
                  message();
                }}
                className={["sc-profilepage", "button primary"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Message"}
              </button>
            </Modal>
          </>
        ) : (
          <>
            {state.meeting ? (
              <>
                <Modal
                  aria-label={"Send a meeting request"}
                  onClose={() => (state.meeting = false)}
                  className={["sc-profilepage", "modal"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <button
                    aria-label={"Close meeting request"}
                    onClick={() => (state.meeting = false)}
                    className={["sc-profilepage", "close"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    {"×"}
                  </button>
                  <h2 className={["sc-profilepage"].filter(Boolean).join(" ")}>
                    {"Nice to meet again."}
                  </h2>
                  <p className={["sc-profilepage"].filter(Boolean).join(" ")}>
                    {"Help "}
                    {person.name.split(" ")[0]}
                    {
                      " remember where you met. They’ll need to accept your request before personal details are shared."
                    }
                  </p>
                  <form
                    onSubmit={sendRequest}
                    className={["sc-profilepage", "form-grid"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    <label
                      className={["sc-profilepage"].filter(Boolean).join(" ")}
                    >
                      {"Where did you meet?"}
                      <textarea
                        required
                        placeholder={"at crafting night at xHain…"}
                        maxLength={500}
                        value={state.context}
                        onChange={(event) => {
                          state.context = event.currentTarget.value;
                        }}
                        className={["sc-profilepage"].filter(Boolean).join(" ")}
                      ></textarea>
                    </label>
                    <button
                      className={["sc-profilepage", "button primary"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {"Send meeting request"}
                    </button>
                  </form>
                </Modal>
              </>
            ) : null}
          </>
        )}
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
                {/*
                  "Visiting / travel location": who would see that you're visiting a city
                  (city level, with an end time). Never plain followers. Saved at once on
                  this device, separately from the profile form.
                */}
                <fieldset className="sc-profilepage visit-privacy">
                  <legend>Visiting / travel location</legend>
                  <p className="sc-profilepage visit-privacy-hint">
                    When you visit another city, who may see “in that city until …” on their map? City level only, never followers.
                  </p>
                  <div role="radiogroup" aria-label="Who sees your visits" className="sc-profilepage visit-options">
                    {visitAudienceOptions.map((option) => (
                      <label key={option.value} className="sc-profilepage visit-option">
                        <input
                          type="radio"
                          name="visit-audience"
                          value={option.value}
                          checked={demoSettings.visitAudience === option.value}
                          onChange={(event) => setVisitAudience(event.currentTarget.value)}
                        />
                        <span>
                          {option.label}
                          {option.value === "met" ? <small> (default)</small> : null}
                        </span>
                      </label>
                    ))}
                  </div>
                  <div className="sc-profilepage visit-pause">
                    <span role="status">{demoSettings.visitPaused ? "Visits are hidden for now." : "Visits are shared with the people above."}</span>
                    <button
                      type="button"
                      aria-pressed={demoSettings.visitPaused}
                      onClick={() => setVisitPaused(!demoSettings.visitPaused)}
                      className="sc-profilepage button outline"
                    >
                      {demoSettings.visitPaused ? "Share again" : "Hide now"}
                    </button>
                  </div>
                </fieldset>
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
                src={activeProject.image}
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
                        src={personById(id).avatar}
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
