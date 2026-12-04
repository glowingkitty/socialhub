import AvatarViewer from "#lib/components/AvatarViewer";
import ProfileZoomImage from "#lib/components/ProfileZoomImage";
import { backgroundOf } from "#lib/profile-backgrounds";
import EventComposer from "#lib/components/EventComposer";
import ContactMediaViewer from "#lib/components/ContactMediaViewer";
import { avatarSrc } from "#lib/media";
import { social } from "#lib/social";
import MessageRequestSheet from "#lib/components/MessageRequestSheet";
import PublicProfileForm from "#lib/components/PublicProfileForm";
import { draftFromContact } from "#lib/demo";
import { backend, REAL_BACKEND } from "#lib/backend";
import {
  Fragment,
  useEffect,
  useState,
  useLayoutEffect,
  useRef,
  type ReactNode,
  type FormEvent,
} from "react";
import { useStore } from "#lib/store";
import { useAction } from "#lib/react-utils";
import Modal from "#lib/Modal";
import { useGuestAccount } from "#lib/backend/guest";
import { localProfile } from "#lib/local-profile";
import { friendlyError } from "#lib/backend/errors";
import {
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "./page-state";
import "./ProfilePage.css";
import "#lib/components/LocalProfileSheet.css";
import Icon from "#lib/components/Icon";
import { sectionHref } from "#lib/navigation";
import { openPanel } from "#lib/panels";
import { ownPostTarget, clearOwnPostTarget } from "#lib/own-post-route";
import { usePage } from "#lib/router";
import PublicProfileBanner from "#lib/components/PublicProfileBanner";
import ProjectCard from "#lib/components/ProjectCard";
import ProjectComposer from "#lib/components/ProjectComposer";
import type { Project } from "#lib/types";
import { goto } from "#lib/router";
import { fillerPosts } from "#lib/demo-filler";
import { demo, personById, saveDemo, startChat, notify } from "#lib/demo";
import ProfileHeader, { type Relation } from "#lib/components/ProfileHeader";
import ProfilePosts from "#lib/components/ProfilePosts";
import ViewControls from "#lib/components/ViewControls";
import { canViewPost } from "#lib/circles";
import { mutualConnections } from "#lib/mutual";
import { relationOf } from "#lib/circle-order";
import { fixtureSharedEntries, type MessengerEntry } from "#lib/private-messengers";
import ProfileCard from "#lib/components/ProfileCard";
import EventsPage from "./EventsPage";
import HomeAddressInput from "#lib/components/HomeAddressInput";
import ProfileCards from "#lib/components/ProfileCards";
import PrivateMessengers from "#lib/components/PrivateMessengers";
import OwnSharedProfile from "#lib/components/OwnSharedProfile";
import ProfileImagesEditor from "#lib/components/ProfileImagesEditor";
import ProfileBackgroundsEditor from "#lib/components/ProfileBackgroundsEditor";
import ProfileMediaSheet, { type ProfileMediaKind } from "#lib/components/ProfileMediaSheet";
import InterestChips from "#lib/components/InterestChips";
import InterestPicker from "#lib/components/InterestPicker";
import InterestsEditor from "#lib/components/InterestsEditor";
import ProfileInterestsStep from "#lib/components/ProfileInterestsStep";
import { ownInterests, ownMatchKeys, splitInterests, visibleInterests, type OwnInterest } from "#lib/interests";
import ProfileNamesForm from "#lib/components/ProfileNamesForm";
import VerifyProfileCard from "#lib/components/VerifyProfileCard";
import { hideVerifyCard, openVerification, refreshVerification, showVerifyCard, verification } from "#lib/verification/state";
import { contactDisplayName } from "#lib/demo";
import { reducedMotion } from "#lib/motion";
import { browserInviteEnvironment, inviteTarget, sendInvite, messageTarget } from "#lib/invite";
import type { HomeAddress, Post, SavedContact } from "#lib/types";
interface Props {
  personId?: string;
  /** A manually saved contact: same profile, About me first, invite states elsewhere. */
  contact?: SavedContact;
  onEdit?: () => void;
  onDelete?: () => void;
  onBack?: () => void;
  panel?: boolean;
  publicView?: boolean;
  guestSample?: boolean;
  initialTab?: string;
  backLabel?: string;
}

/**
 * What a person shares with people they met. Real accounts: the entries from their private
 * profile (saved with `via: "shared"` in your record for them, shown by PrivateMessengers itself).
 * Fixtures: the demo's stand-in, from their handle.
 */
function sharedEntries(person: { handle: string; contacts?: Parameters<typeof fixtureSharedEntries>[0] }): MessengerEntry[] {
  if (REAL_BACKEND) return [];
  const handle = person.handle.replace(/^@/, "");
  return fixtureSharedEntries(person.contacts ?? { signal: `${handle}.01`, email: `${handle}@example.test` });
}

/** One tab bar for every profile; saved contacts start on About me. */
const MUTUAL_TAB = "We both have met";
const PERSON_TABS = ["Posts", "About me", MUTUAL_TAB, "Events", "Projects"];
const CONTACT_TABS = ["About me", "Posts", MUTUAL_TAB, "Events", "Projects"];

export default function ProfilePage({
  personId = "me",
  contact,
  onEdit,
  onDelete,
  onBack,
  panel = false,
  publicView = false,
  guestSample = false,
  initialTab = "",
  backLabel = "People",
}: Props) {
  useStore();
  const page = usePage();
  const state = useMutableState(() => ({
    /** The message request sheet is open (docs/specs/message-requests.md). */
    messageRequest: false,
    tab: "Posts",
    signup: false,
    signupName: "",
    signupEmail: "",
    editing: false,
    draftName: "",
    draftAbout: "",
    draftAddress: null as HomeAddress | null,
    draftInterests: [] as OwnInterest[],
    /** Demo signup: the optional interests step after the profile is created. */
    signupInterests: false,
    // Close-friend changes re-render (a preview's contact is a plain object).
    closeFriendTick: 0,
    closeFriendNote: "",
    /** Guest: the username being edited (null when the rename sheet is closed). */
    renaming: null as string | null,
    /** Signed-up account: the Edit profile sheet with the private and public photo. */
    editingImages: false,
    /** Own profile: the picture or background sheet opened by tapping it. */
    mediaSheet: null as ProfileMediaKind | null,
  }));
  const guestAccount = useGuestAccount();
  // Own profile: the verification state for the recommendation card and the badge.
  useEffect(() => {
    if (personId === "me") void refreshVerification();
  }, [personId]);
  const metHere = useRef<HTMLElement>(null);
  const scrollToMet = useRef(false);
  const pictureOrigin = useRef<HTMLElement | null>(null);
  const refs = useRef({}).current;
  // The guest preview's sample profiles are demo filler: never shown as connections.
  let person = guestSample ? { ...personById(personId), dummy: true } : personById(personId),
    own = personId === "me";
  const target = own ? ownPostTarget(page.url) : null;

  let publicProfile =
    publicView ||
    page.url.searchParams.get("view") === "public" ||
    page.url.searchParams.get("preset") === "public";

  let displayPerson =
    personId === "me" && page.url.searchParams.get("name")
      ? { ...person, name: page.url.searchParams.get("name")!.slice(0, 80) }
      : person;
  // Real account, own public view: the public photo (what everyone sees), not the private one.
  if (own && publicProfile && person.publicAvatar !== undefined)
    displayPerson = { ...displayPerson, avatar: person.publicAvatar, avatarAi: person.publicAvatarAi };
  // …and the public background.
  if (own && publicProfile && person.publicBackground !== undefined)
    displayPerson = { ...displayPerson, background: person.publicBackground };
  // The verified badge belongs to the private photo: never on a public profile.
  if (publicProfile && displayPerson.verified) displayPerson = { ...displayPerson, verified: undefined };

  // Real build: this person's projects as this account may see them (end-to-end encrypted
  // ones are opened by the core). The demo keeps its sample projects.
  const [realProjects, setRealProjects] = useState<Project[] | null>(null);
  const [composingProject, setComposingProject] = useState(false);
  const [composingEvent, setComposingEvent] = useState(false);
  const [projectsRevision, setProjectsRevision] = useState(0);
  useEffect(() => {
    if (!REAL_BACKEND || guestSample) return;
    let live = true;
    void backend().projects?.of(personId).then((list) => { if (live) setRealProjects(list); }).catch(() => { if (live) setRealProjects([]); });
    return () => { live = false; };
  }, [personId, projectsRevision, guestSample]);
  const profileProjects = REAL_BACKEND && !guestSample ? realProjects ?? [] : demo.projects.filter((project) =>
    project.memberIds.includes(personId),
  );

  const mediaContact = contact ? demo.contacts.find(({ id }) => id === contact.id) ?? contact : undefined;
  const ownMediaEditable = REAL_BACKEND && own && !publicProfile && !contact && backend().profileImages?.available();
  const shownBackground = backgroundOf(displayPerson);
  const readOnlyMedia = state.mediaSheet === "background" ? shownBackground?.header : displayPerson.avatar ? avatarSrc(displayPerson) : undefined;
  const tabKey = contact ? `contact:${contact.id}` : personId;
  // Only real shared connections; the tab is left out when there are none.
  const mutuals = contact || own ? [] : mutualConnections(person, demo.people);
  const tabs = (contact ? CONTACT_TABS : PERSON_TABS).filter((tab) => tab !== MUTUAL_TAB || mutuals.length > 0);
  useEffect(() => {
    if (target) {
      state.tab = "Posts";
      return;
    }
    const wanted = initialTab || demo.profileTabs[tabKey];
    state.tab = wanted && tabs.includes(wanted) ? wanted : tabs[0];
  }, [initialTab, tabKey, demo.profileTabs[tabKey], target?.id, target?.comments, tabs.length]);

  function selectTab(value: string) {
    if (target && value !== "Posts") clearOwnPostTarget();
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
    state.signupInterests = true;
    goto(sectionHref("profile"));
    notify("Your browser-local demo profile is ready.");
  }

  let requestSent = !!demo.meetingRequests[personId];

  // Real backend: this person's own posts page (own posts include their moderation state).
  const [remotePosts, setRemotePosts] = useState<Post[]>([]);
  useEffect(() => {
    const load = backend().posts.authorPosts;
    if (guestSample || !load) return;
    let live = true;
    void load(personId).then((list) => { if (live) setRemotePosts(list); }).catch(() => {});
    return () => { live = false; };
  }, [personId, guestSample, demo.posts.length]);
  const loaded = new Set(demo.posts.map((p) => p.id));
  let personPosts = (guestSample ? fillerPosts : [...demo.posts, ...remotePosts.filter((p) => !loaded.has(p.id))]).filter(
    (p) =>
      p.authorId === person.id &&
      canViewPost(p, person, demo.me.id) &&
      (!publicProfile && !guestSample || p.audience === "public"),
  );

  const realEvents = REAL_BACKEND && !guestSample;
  const personEvents = demo.events.filter((event) => {
    if (realEvents && (event.dummy || !event.body)) return false;
    return own && realEvents && !publicProfile ||
      event.attendees.includes(person.id) || event.hostId === person.id || (own && event.going);
  });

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
      const peer = contact.accounts?.find(({ kind }) => kind === "socialhub-peer")?.raw;
      const chats = backend().chats;
      if (peer && chats) {
        void backend().refreshPeople?.().then(() => {
          if (!demo.people.some(({ id, connected }) => id === peer && connected)) {
            notify("You can chat once they accept your connection.");
            return;
          }
          return chats.create(peer).then((id) => goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${id}` } })));
        }).catch((error: Error) => notify(error.message));
        return;
      }
      const target = messageTarget(contact);
      if (target) browserInviteEnvironment(notify).open(target.href);
      else notify("No messenger or phone number saved for this contact.");
      return;
    }
    function showChat(id: string) {
      if (panel) openPanel({ kind: "chat", id });
      else void goto(sectionHref("chats", { query: { panel: `chat:${id}` } }));
    }
    const existing = demo.conversations.find((c) => !c.group && c.personIds.length === 1 && c.personIds[0] === person.id);
    // People you haven't met get a message request (docs/specs/message-requests.md).
    if (!person.connected && !existing && (person.id.startsWith("acct:") || person.publicDirectory)) {
      // Guests keep the same Message button; tapping it explains why and offers sign-up.
      if (guestAccount) {
        notify("Sign up to send message requests.");
        guestAccount("signup");
        return;
      }
      const sent = social.messageOutgoing.find((request) => request.personId === person.id);
      if (sent?.state === "accepted" && sent.chatId) {
        showChat(sent.chatId);
        return;
      }
      if (sent) {
        notify(`Request sent. ${person.name} hasn’t replied yet.`);
        return;
      }
      state.messageRequest = true;
      return;
    }
    const chats = backend().chats;
    if (chats && person.id.startsWith("acct:")) {
      void chats.create(person.id).then(showChat, (error: Error) => notify(error.message));
      return;
    }
    startChat(person);
    showChat(demo.selectedChat);
  }

  async function sendMessageRequest(text: string) {
    const api = backend().messageRequests;
    if (api) await api.send(person.id, text);
    else social.messageOutgoing = [...social.messageOutgoing, {
      id: `demo-sent-${person.id}`, personId: person.id, name: person.name, username: person.handle, city: person.homeCity ?? null,
      avatar: avatarSrc(person), text, state: "pending", chatId: null,
    }];
  }

  function edit() {
    state.draftName = person.name;
    state.draftAbout = person.about;
    state.draftAddress = person.homeAddress ? { ...person.homeAddress } : null;
    state.draftInterests = ownInterests(person);
    state.editing = true;
  }

  function saveProfile(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!state.draftName.trim()) return;
    person.name = state.draftName.trim();
    person.about = state.draftAbout.trim();
    if (state.draftAddress) person.homeAddress = JSON.parse(JSON.stringify(state.draftAddress));
    else delete person.homeAddress;
    Object.assign(person, splitInterests(state.draftInterests));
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

  async function invite() {
    if (!contact) return;
    const invites = backend().invites;
    try {
      if (REAL_BACKEND && !invites?.available()) {
        guestAccount?.("signup");
        return;
      }
      const url = await invites?.contactLink?.(contact.id);
      if (REAL_BACKEND && !url) throw new Error("invite_unavailable");
      const env = browserInviteEnvironment(notify);
      if (REAL_BACKEND) env.open = (href) => location.assign(href);
      await sendInvite(inviteTarget(contact, contactDisplayName(contact).split(" ")[0], url), env);
    } catch (error) {
      notify(friendlyError(error, "Couldn’t open the invite. Try again."));
    }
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
        {(contact || (state.tab !== "Posts" && state.tab !== "Events")) && (
          <ViewControls filterId={`profile-${person.id}-${state.tab}`} mapOn={false} restoreOnly />
        )}
        <ProfileHeader
          readOnly={guestSample}
          dummy={guestSample}
          person={contact ? undefined : displayPerson}
          contact={contact}
          own={own && !publicProfile && !contact}
          pending={requestSent}
          pendingMessage={social.messageOutgoing.some((request) => request.personId === person.id && request.state === "pending")}
          hideMeet={!!guestAccount || !!displayPerson.publicDirectory}
          onFollow={follow}
          onMessage={!contact && !displayPerson.connected && displayPerson.messageRequests === false ? undefined : message}
          onMeet={sendMeetingRequest}
          onWithdraw={withdrawMeetingRequest}
          onRelation={setRelation}
          onRemoveConnection={removeConnection}
          onInvite={invite}
          onEdit={REAL_BACKEND
            ? guestAccount && own ? () => (state.renaming = localProfile.name)
              : own && backend().profileImages?.available() ? () => (state.editingImages = true) : undefined
            : edit}
          onMetAt={showMetHere}
          onEditPicture={mediaContact || ownMediaEditable || displayPerson.avatar ? (origin) => {
            pictureOrigin.current = origin;
            state.mediaSheet = "picture";
          } : undefined}
          onEditBackground={mediaContact || shownBackground || (ownMediaEditable && backend().profileBackgrounds?.available())
            ? () => { pictureOrigin.current = null; state.mediaSheet = "background"; } : undefined}
          mediaEditable={!!(mediaContact || ownMediaEditable)}
        ></ProfileHeader>
        {state.messageRequest ? (
          <MessageRequestSheet name={displayPerson.name} onSend={sendMessageRequest} onClose={() => (state.messageRequest = false)} />
        ) : null}
        {state.mediaSheet ? (
          mediaContact
            ? <ContactMediaViewer contact={mediaContact} kind={state.mediaSheet} origin={pictureOrigin.current} onClose={() => (state.mediaSheet = null)} />
            : ownMediaEditable
              ? <ProfileMediaSheet kind={state.mediaSheet} origin={pictureOrigin.current} name={displayPerson.privateName || displayPerson.name} onClose={() => (state.mediaSheet = null)} />
              : readOnlyMedia ? <AvatarViewer aria-label={state.mediaSheet === "picture" ? "Profile picture" : "Profile background"}
                  origin={pictureOrigin.current} onClose={() => (state.mediaSheet = null)}
                  header={(close) => <div className="av-heading"><h2>{state.mediaSheet === "picture" ? "Profile picture" : "Profile background"}</h2>
                    <button className="button outline" type="button" onClick={close}>Close</button></div>}>
                  <ProfileZoomImage key={readOnlyMedia} src={readOnlyMedia} alt={displayPerson.name} />
                </AvatarViewer> : null
        ) : null}
        <p role="status" className="sc-profilepage sr-only">
          {state.closeFriendNote}
        </p>
        {own && !publicProfile && !contact && !guestSample && showVerifyCard() ? (
          <div className="sc-profilepage page-content narrow verify-card-wrap">
            <VerifyProfileCard
              expired={verification.status?.state === "expired"}
              onVerify={openVerification}
              onHide={() => {
                hideVerifyCard();
                notify("You can verify your profile any time from the settings menu.");
              }}
            />
          </div>
        ) : null}
        <div
          className={["sc-profilepage", "page-content narrow", !contact && state.tab === "Posts" && "profile-posts-tab"]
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
            <ProfilePosts key={person.id} personId={person.id} posts={personPosts} name={person.name}
              own={own && !publicProfile} dummy={guestSample} target={target} />
          ) : (
            <>
              {state.tab === "About me" ? (
                <>
                  {own && !publicProfile && REAL_BACKEND ? <OwnSharedProfile /> : null}
                  {!own && !publicProfile && !guestSample && relationOf(person) !== "other" ? (
                    <PrivateMessengers person={person} shared={sharedEntries(person)} />
                  ) : null}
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
                    {/* Public first, then private ones for people they've met; shared ones are highlighted (compared on this device). */}
                    <InterestChips
                      items={visibleInterests(person, { own, publicView: publicProfile || guestSample, met: !guestSample && relationOf(person) !== "other" })}
                      mine={ownMatchKeys(demo.me)}
                      own={own}
                    />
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
                    {!own && !publicProfile && !guestSample && relationOf(person) === "other" ? (
                      <p className={["sc-profilepage", "muted"].join(" ")}>
                        {"Personal contact details are shared after a meeting request is accepted."}
                      </p>
                    ) : null}
                  </section>
                  {!own && !publicProfile && !guestSample && relationOf(person) !== "other" ? (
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
                        {mutuals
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
                          <EventsPage profile={{ personId: person.id, items: personEvents, nearby: own && realEvents && !publicProfile }} />
                          {own && !guestSample && !publicProfile ? <button type="button" className="add-fab profile-gathering-add" aria-label="Create event" onClick={() => setComposingEvent(true)}>+</button> : null}
                          {composingEvent ? <EventComposer onClose={() => setComposingEvent(false)}
                            onSaved={(id) => openPanel({ kind: "event", id }, { preserveParent: true })} /> : null}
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
                                  onOpen={() => {
                                    if (page.url.pathname.startsWith("/dev/preview/")) {
                                      void goto(sectionHref("people", { query: { panel: `project:${project.id}` } }));
                                    } else {
                                      void openPanel({ kind: "project", id: project.id }, { preserveParent: true });
                                    }
                                  }}
                                ></ProjectCard>
                              </Fragment>
                            ))}
                            {own && !guestSample && !publicProfile ? (
                              <button type="button" className="add-fab profile-gathering-add" aria-label="Create project" onClick={() => setComposingProject(true)}>+</button>
                            ) : null}
                            {composingProject ? (
                              <ProjectComposer onClose={() => setComposingProject(false)} onSaved={() => setProjectsRevision((n) => n + 1)} />
                            ) : null}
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
                <fieldset className="sc-profilepage own-interests">
                  <legend>Interests</legend>
                  <InterestPicker value={state.draftInterests} onChange={(next) => (state.draftInterests = next)}
                    checkTag={(tag, visibility) => backend().interests!.check(tag, visibility)} />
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
        {state.editingImages ? (
          <Modal className="sc-profilepage modal profile-images-sheet" aria-labelledby="profile-images-title" onClose={() => (state.editingImages = false)}>
            <button aria-label="Close edit profile" onClick={() => (state.editingImages = false)} className="sc-profilepage close">×</button>
            <h2 id="profile-images-title" className="sc-profilepage">Edit profile</h2>
            <p className="sc-profilepage muted">Your private name and photo are for people you meet; your username and public photo are what everyone sees.</p>
            <OwnNamesEditor guest={false} />
            <PublicProfileForm />
            <ProfileImagesEditor />
            <ProfileBackgroundsEditor />
            <InterestsEditor />
          </Modal>
        ) : null}
        {state.renaming !== null ? (
          <Modal className="local-profile-sheet" aria-labelledby="rename-title" onClose={() => (state.renaming = null)}>
            <h2 id="rename-title" className="local-profile-title">Edit profile</h2>
            <OwnNamesEditor guest onDone={() => (state.renaming = null)} />
            {/* A guest's interests are private only (no public profile without an account). */}
            <InterestsEditor />
          </Modal>
        ) : null}
        {state.signupInterests ? (
          <Modal className="sc-profilepage modal" aria-labelledby="profile-interests-title" onClose={() => (state.signupInterests = false)}>
            <button aria-label="Close interests" onClick={() => (state.signupInterests = false)} className="sc-profilepage close">×</button>
            <ProfileInterestsStep onDone={() => (state.signupInterests = false)} />
          </Modal>
        ) : null}
      </div>
    </>
  );
}

/**
 * Edit profile (real build): the public username next to the private name. The private name
 * is read from and saved to the end-to-end encrypted private profile through the core. Guests
 * have no username (30 Nov 2026): their private name is their only, required name.
 */
function OwnNamesEditor({ guest, onDone }: { guest: boolean; onDone?: () => void }) {
  const api = backend().sharedProfile;
  const [privateName, setPrivateName] = useState<string | null>(api ? null : "");
  useEffect(() => {
    let active = true;
    const fallback = guest ? localProfile.name : "";
    void api?.get().then((shared) => active && setPrivateName(shared.name || fallback), () => active && setPrivateName(fallback));
    return () => { active = false; };
  }, [api, guest]);
  if (privateName === null) return <p className="local-profile-help" role="status">Loading your profile…</p>;
  async function save(change: { privateName?: string }) {
    try {
      if (change.privateName !== undefined && api) setPrivateName((await api.setName(change.privateName)).name ?? "");
    } catch (error) {
      throw new Error(friendlyError(error as Error));
    }
    if (change.privateName !== undefined) notify("Saved. Your connections see it end-to-end encrypted.");
    onDone?.();
  }
  return (
    <ProfileNamesForm username={guest ? "" : localProfile.username} nameRequired={guest}
      privateName={privateName} onSave={save} onCancel={onDone} />
  );
}
