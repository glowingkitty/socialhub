import { startCall } from "#lib/calls/state";
import ProfileSections from "#lib/components/ProfileSections";
import Lucide from "#lib/components/Lucide";
import { REFINED } from "#lib/refined";
import { SECTION_ICONS } from "#lib/refined-icons";
import AddGlyph from "#lib/components/AddGlyph";
import AvatarViewer from "#lib/components/AvatarViewer";
import ProfileZoomImage from "#lib/components/ProfileZoomImage";
import { language, t, tRich, useLanguage, type MessageKey, type MessageParams } from "#lib/i18n";
import ProfilePictureCarousel from "#lib/components/ProfilePictureCarousel";
import { useProfilePictures } from "#lib/profile-pictures";
import { setPictureReplyDraft } from "#lib/picture-reply";
import type { ProfilePicture } from "#lib/backend/types";
import { backgroundOf } from "#lib/profile-backgrounds";
import { CENTER, HEADER_ASPECT, PICTURE_ASPECT } from "#lib/profile-crop";
import { useCroppedImage } from "#lib/use-cropped-image";
import { testProfileMediaEnabled } from "#lib/backend/test-profile-media";
import EventComposer from "#lib/components/EventComposer";
import ContactMediaViewer from "#lib/components/ContactMediaViewer";
import { avatarSrc } from "#lib/media";
import { pollSocial, social } from "#lib/social";
import { requestChatFor } from "#lib/request-chats";
import { contactPerson } from "#lib/contact-cards";
import { connectToCall, scanChatFor, scannedPeerOf } from "#lib/scan-chats";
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
import { hasLocalProfile, localProfile } from "#lib/local-profile";
import { linkFor, profileLinkProblem, profileLinkSheet } from "#lib/profile-link";
import { startLinkChat } from "#lib/components/ProfileLinkSheet";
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
import PaneClose from "#lib/components/PaneClose";
import { sectionHref } from "#lib/navigation";
import { openPanel } from "#lib/panels";
import { ownPostTarget, clearOwnPostTarget } from "#lib/own-post-route";
import { usePage } from "#lib/router";
import PublicProfileBanner from "#lib/components/PublicProfileBanner";
import ProjectCard from "#lib/components/ProjectCard";
import "#lib/components/ProjectOpen.css";
import ProjectComposer from "#lib/components/ProjectComposer";
import type { Project } from "#lib/types";
import { goto } from "#lib/router";
import { fillerPosts } from "#lib/demo-filler";
import { demo, personById, saveDemo, startChat, notify } from "#lib/demo";
import { blockFromChat, isBlocked, unblockPerson } from "#lib/blocks";
import { ConfirmSheet } from "#lib/components/ProfileHeader";
import ContactImageCrop from "#lib/components/ContactImageCrop";
import { ImageFileInput } from "#lib/components/ImageUpload";
import ReportDialog from "#lib/components/ReportDialog";
import { useMetOpening } from "#lib/met-opening";
import MetSheet from "#lib/components/MetSheet";
import PersonGrid from "#lib/components/PersonGrid";
import SectionHeader from "#lib/components/SectionHeader";
import { metPlaceOf, saveMetPlace } from "#lib/met-place";
import ProfileHeader, { type Relation } from "#lib/components/ProfileHeader";
import { lastSeenLine } from "#lib/last-seen";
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
import { allowedProfile, genderLabel } from "#lib/people-filters";
import OwnAbout from "#lib/components/OwnAbout";
import StoryView from "#lib/components/StoryView";
import { mergeStory } from "#lib/about-story";
import { useAvatarSrc } from "#lib/use-avatar-src";
import PublicLinks from "#lib/components/PublicLinks";
import { applyPublicProfile, loadPublicDetails, ownPublic } from "#lib/public-directory";
import { canShareProfile } from "#lib/profile-share";
import ProfileShareSheet from "#lib/components/ProfileShareSheet";
import { ownProfileApi } from "#lib/own-profile";
import ProfileImagesEditor from "#lib/components/ProfileImagesEditor";
import ProfileBackgroundsEditor from "#lib/components/ProfileBackgroundsEditor";
import ProfileMediaSheet, { type ProfileMediaKind } from "#lib/components/ProfileMediaSheet";
import InterestChips from "#lib/components/InterestChips";
import InterestPicker from "#lib/components/InterestPicker";
import InterestsEditor from "#lib/components/InterestsEditor";
import { ContactImportFlow } from "./SignalImportPage";
import ProfileInterestsStep from "#lib/components/ProfileInterestsStep";
import { ownInterests, ownMatchKeys, splitInterests, visibleInterests, type OwnInterest } from "#lib/interests";
import ProfileNamesForm from "#lib/components/ProfileNamesForm";
import PhotoConfirmation from "#lib/components/PhotoConfirmation";
import { questionContext } from "#lib/photo-question-context";
import type { PhotoConfirmation as Confirmation } from "#lib/backend/types";
import { contactDisplayName } from "#lib/demo";
import { reducedMotion } from "#lib/motion";
import { openContactChat, messageTarget } from "#lib/invite";
import { canInviteContact, inviteContact } from "#lib/contact-invite";
import Glyph, { type ProfileGlyph } from "#lib/components/ProfileGlyphs";
import type { HomeAddress, Post, SavedContact } from "#lib/types";
import { goingPeople } from "#lib/event-people";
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

/** One tab bar for every profile; saved contacts start on About me. The English names are the
 * tab ids (saved in `demo.profileTabs`, used by tests); TAB_LABELS translates them. */
const MUTUAL_TAB = "We both have met"; // i18n-ignore: tab id
const PERSON_TABS = ["Posts", "About me", MUTUAL_TAB, "Events", "Projects"]; // i18n-ignore: tab ids
const CONTACT_TABS = ["About me", "Posts", MUTUAL_TAB, "Events", "Projects"]; // i18n-ignore: tab ids
/** A message key without placeholders (keys built from data are cast to it). */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];
const TAB_LABELS: Record<string, PlainKey> = {
  Posts: "common.posts", "About me": "profile.tabAbout", [MUTUAL_TAB]: "profile.tabMutual", Events: "common.events", Projects: "profile.tabProjects",
};
const TAB_GLYPHS: Record<string, ProfileGlyph> = { Posts: "posts", Events: "events", Projects: "projects", [MUTUAL_TAB]: "mutual" };
const tabLabel = (tab: string) => (REFINED && tab === MUTUAL_TAB ? t("people.bothMet") : TAB_LABELS[tab] ? t(TAB_LABELS[tab]) : tab);

export default function ProfilePage({
  personId: wantedPerson = "me",
  contact,
  onEdit,
  onDelete,
  onBack,
  panel = false,
  publicView = false,
  guestSample = false,
  initialTab = "",
  backLabel,
}: Props) {
  useStore();
  useLanguage();
  const page = usePage();
  // Just scanned and not connected yet (owner, 1 Jan 2027): their profile with what everyone may see,
  // and what their code shared; not an entry to edit, and nobody to invite.
  const scannedPeer = scannedPeerOf(contact);
  const personId = scannedPeer ?? wantedPerson;
  const [scannedDetails, setScannedDetails] = useState<Person>();
  useEffect(() => {
    if (!scannedPeer) return;
    let live = true;
    const details = { id: scannedPeer } as Person;
    void loadPublicDetails(details).then(() => { if (live) setScannedDetails(details); });
    return () => { live = false; };
  }, [scannedPeer]);
  const state = useMutableState(() => ({
    /** Block and report from the profile (owner, 6 Dec 2026). */
    blockAsk: false,
    reporting: false,
    /** Refined design: "Where you met" is open. */
    metSheet: false,
    /** The message request sheet is open (docs/specs/message-requests.md). */
    tab: "Posts",
    signup: false,
    signupName: "",
    signupEmail: "",
    /** Demo signup: the optional interests step after the profile is created. */
    signupInterests: false,
    signupPeople: false,
    // Close-friend changes re-render (a preview's contact is a plain object).
    closeFriendTick: 0,
    closeFriendNote: "",
    /** Share this public profile (ProfileShareSheet). */
    sharing: false,
    /** Own profile: the picture or background sheet opened by tapping it. */
    mediaSheet: null as ProfileMediaKind | null,
  }));
  const guestAccount = useGuestAccount();
  // This profile was opened through its owner's profile link (with the code).
  const viaLink = !!linkFor(personId);
  const metHere = useRef<HTMLElement>(null);
  const scrollToMet = useRef(false);
  const pictureOrigin = useRef<HTMLElement | null>(null);
  const refs = useRef({}).current;
  // The guest preview's sample profiles are demo filler: never shown as connections.
  let person = scannedPeer && contact ? { interests: [], ...contactPerson(contact), ...(scannedDetails?.id === scannedPeer ? scannedDetails : {}), id: scannedPeer, connected: false } as Person : guestSample ? { ...personById(personId), dummy: true } : personById(personId),
    own = personId === "me";
  const metOpening = useMetOpening(contact ? contact.meetingPlace : person && metPlaceOf(person));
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
    displayPerson = { ...displayPerson, avatar: person.publicAvatar };
  // …and the public background.
  if (own && publicProfile && person.publicBackground !== undefined)
    displayPerson = { ...displayPerson, background: person.publicBackground };
  // The verified badge belongs to the private photo: never on a public profile.
  if (publicProfile && displayPerson.verified) displayPerson = { ...displayPerson, verified: undefined };

  // Your own About me is edited in place (owner request, 5 Dec 2026); the public view shows
  // what everyone sees.
  const ownEditable = own && !publicProfile && !contact && !guestSample;
  const nameEditor = useRef<(() => void) | null>(null);
  const aboutPerson = own && publicProfile ? { ...person, publicAbout: person.publicAbout ?? ownPublic.about ?? undefined, publicLinks: ownPublic.links } : person;
  const connectedView = !publicProfile && !guestSample && relationOf(person) !== "other";
  // Someone else's profile (Block and Report); a guest gets the guest card instead of the tabs.
  const otherPerson = !own && !contact && !guestSample && !person.dummy;
  const profileImages = backend().profileImages;
  const [photoConfirmation, setPhotoConfirmation] = useState<{ person: string; value: Confirmation | null }>();
  const shownConfirmation = photoConfirmation?.person === personId && !publicProfile ? photoConfirmation.value : null;
  useEffect(() => {
    if (publicProfile || contact || guestSample || (!own && !personId.startsWith("acct:"))) return;
    let active = true;
    void profileImages?.confirmation?.(personId).then(value => {
      if (active) setPhotoConfirmation({ person: personId, value });
    }).catch(() => undefined);
    return () => { active = false; };
  }, [profileImages, personId, publicProfile, contact, guestSample, own, displayPerson.avatar]);
  const guestPerson = otherPerson && !!person.guest;
  const blocked = otherPerson && isBlocked(person.id);
  const safetyActions = otherPerson ? (
    <div className="sc-profilepage profile-safety">
      {blocked ? (
        <button type="button" className="text-button" onClick={() => void unblockPerson(person.id).then(
          () => notify(t("profile.unblocked", { name: person.name.split(" ")[0] })),
          (error) => notify(friendlyError(error, t("profile.unblockFailed"))))}>{t("profile.unblock")}</button>
      ) : (
        <button type="button" className="text-button danger" onClick={() => (state.blockAsk = true)}>{t("profile.block")}</button>
      )}
      <span aria-hidden="true">·</span>
      <button type="button" className="text-button" onClick={() => (state.reporting = true)}>{t("profile.report")}</button>
    </div>
  ) : null;
  /** You share a group with them right now (it vouches for a one-to-one chat with a guest). */
  const sharesGroup = demo.conversations.some((chat) => !!chat.group && chat.personIds.includes(person.id));
  const filterProfile = allowedProfile(person, connectedView && person.meetingKind !== "online");
  const aboutText = (connectedView ? person.privateAbout || person.publicAbout || person.about : aboutPerson.publicAbout || (person.publicDirectory || own ? "" : person.about)) ?? "";
  const aboutCity = (connectedView ? person.privateHomeCity || person.homeCity || person.location : own && publicProfile ? ownPublic.city ?? "" : person.homeCity || person.location) ?? "";
  // Your own public view: what everyone sees (public text and links).
  useEffect(() => {
    if (!own || !publicProfile || guestSample) return;
    void ownProfileApi(!guestAccount)?.publicFields?.().then(applyPublicProfile, () => {});
  }, [own, publicProfile, guestSample]);
  // A listed person's public "about me" and links come with their single profile, not the list.
  useEffect(() => {
    if (own || guestSample || scannedPeer || !person.id.startsWith("acct:")) return;
    const one = REAL_BACKEND && !guestAccount ? backend().directory?.person : undefined;
    void loadPublicDetails(person, one);
  }, [person.id, own, guestSample]);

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

  const contactPhotoInput = useRef<HTMLInputElement>(null);
  const [contactPhotoFile, setContactPhotoFile] = useState<File>();
  const mediaContact = contact && !scannedPeer ? demo.contacts.find(({ id }) => id === contact.id) ?? contact : undefined;
  // Signed-up accounts (tests may stand in for them: backend/test-profile-media.ts).
  const ownMediaEditable = (REAL_BACKEND || testProfileMediaEnabled()) && own && !publicProfile && !contact && backend().profileImages?.available();
  const shownBackground = backgroundOf(displayPerson);
  // Full screen shows the large size (≈2048 px) of someone else's picture.
  const largeAvatar = useAvatarSrc(displayPerson, "large");
  // Full screen shows the same crop as the header or the circle (docs/specs/profile-images.md
  // "Crop before upload"): older, uncropped pictures are cut to it here.
  const readOnlyMedia = useCroppedImage(
    state.mediaSheet === "background" ? shownBackground?.header : state.mediaSheet && displayPerson.avatar ? largeAvatar || undefined : undefined,
    state.mediaSheet === "background" ? HEADER_ASPECT : PICTURE_ASPECT,
    state.mediaSheet === "background" ? shownBackground?.crop.header ?? CENTER : CENTER);
  // Profile picture history (docs/specs/profile-picture-history.md): the pictures this viewer
  // may see, swiped in the full-screen viewer, with likes and Reply.
  const pictureViewer = state.mediaSheet === "picture" && !mediaContact && !ownMediaEditable && !guestSample && !person.dummy;
  const { pictures: allPictures, setPictures } = useProfilePictures(own ? "me" : person.id, pictureViewer);
  // Your own public view shows what everyone sees: the public picture and past ones for everyone.
  const shownPictures = own && publicProfile
    ? allPictures?.filter((p) => p.current ? p.kind === "public" : p.visibility === "everyone") ?? null
    : allPictures;
  const tabKey = contact ? `contact:${contact.id}` : personId;
  // Only real shared connections; the tab is left out when there are none.
  const mutuals = contact || own ? [] : mutualConnections(person, demo.people);
  const [wideTabs, setWideTabs] = useState(() => matchMedia("(min-width: 900px)").matches);
  useEffect(() => {
    const media = matchMedia("(min-width: 900px)");
    const update = () => setWideTabs(media.matches);
    media.addEventListener("change", update);
    return () => media.removeEventListener("change", update);
  }, []);
  const tabOrder = wideTabs && !REFINED
    ? contact ? ["About me", "Posts", "Events", "Projects"] : ["Posts", "Events", "Projects", "About me", MUTUAL_TAB] // i18n-ignore: tab ids
    : contact ? CONTACT_TABS : PERSON_TABS;
  const tabs = tabOrder.filter((tab) => tab !== MUTUAL_TAB || mutuals.length > 0);
  useEffect(() => {
    if (target) {
      state.tab = "Posts";
      return;
    }
    const wanted = initialTab || demo.profileTabs[tabKey];
    state.tab = wanted && tabs.includes(wanted) ? wanted : tabs[0];
  }, [initialTab, tabKey, target?.id, target?.comments, tabs.length]);

  function selectTab(value: string) {
    if (target && value !== "Posts") clearOwnPostTarget();
    state.tab = value;
    demo.profileTabs[tabKey] = value;
    saveDemo();
  }

  // "You met at …": open About me (if needed), then scroll smoothly to We met here.
  function showMetHere() {
    scrollToMet.current = true;
    if (state.tab !== "About me") selectTab("About me"); // i18n-ignore: tab id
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
    notify(t("profile.demoReady"));
  }

  const outgoingMet = social.outgoing.find((request) => request.personId === person.id);
  const incomingMet = social.incoming.find((request) => request.personId === person.id);
  const requestSent = REAL_BACKEND ? !!outgoingMet : !!demo.meetingRequests[personId];
  const linkedChat = demo.conversations.find((chat) => !chat.group && chat.link && chat.personIds[0] === person.id);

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
    if ((realEvents && (event.dummy || !event.body)) || (publicProfile && event.audience !== "public")) return false;
    return event.hostId === person.id || (own
      ? event.going && event.rsvp?.approval !== "pending" && event.rsvp?.approval !== "declined"
      : goingPeople(event).includes(person.id));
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

  function call() {
    const chats = backend().chats;
    if (chats) {
      void chats.create(person.id).then((id) => startCall(id), (error) => notify(friendlyError(error)));
    } else if (!REAL_BACKEND) {
      startChat(person);
      if (demo.selectedChat) void startCall(demo.selectedChat);
    }
  }

  /** Reply to a profile picture: the same chat as Message, with the picture quoted above the composer. */
  function replyToPicture(picture: ProfilePicture) {
    state.mediaSheet = null;
    message({ owner: person.id, picture: picture.id, name: (person.privateName || person.name).split(" ")[0] });
  }

  function message(reply?: { owner: string; picture: string; name: string }) {
    // A saved contact without SocialHub: open their messenger directly (Signal →
    // WhatsApp → Telegram → Instagram, then other links, then SMS).
    if (contact) {
      const peer = contact.accounts?.find(({ kind }) => kind === "socialhub-peer" || kind === "socialhub-profile")?.raw;
      const chats = backend().chats;
      const justScanned = peer && !demo.people.some(({ id, connected }) => id === peer && connected) ? scanChatFor(peer) : null;
      if (justScanned) {
        if (panel) openPanel({ kind: "chat", id: justScanned });
        else void goto(sectionHref("chats", { query: { panel: `chat:${justScanned}` } }));
        return;
      }
      if (peer && chats) {
        void backend().refreshPeople?.().then(() => {
          if (!demo.people.some(({ id, connected }) => id === peer && connected)) {
            notify(t("profile.chatAfterAccept"));
            return;
          }
          return chats.create(peer).then((id) => goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${id}` } })));
        }).catch((error: Error) => notify(error.message));
        return;
      }
      const target = messageTarget(contact);
      if (target) openContactChat(target.href);
      else notify(t("profile.noMessenger"));
      return;
    }
    function showChat(id: string) {
      if (reply) setPictureReplyDraft(id, reply);
      if (panel) openPanel({ kind: "chat", id });
      else void goto(sectionHref("chats", { query: { panel: `chat:${id}` } }));
    }
    // A request chat (lib/request-chats.ts) is not a chat yet: Message reopens it below.
    const existing = demo.conversations.find((c) => !c.group && !c.request && c.personIds.length === 1 && c.personIds[0] === person.id);
    // Opened through their profile link (docs/specs/profile-links.md): a normal chat at once,
    // for accounts and guests alike. Without an identity on this device, the name sheet first.
    if (viaLink && !person.connected && !existing) {
      if (guestAccount && !hasLocalProfile()) {
        profileLinkSheet.personId = person.id;
        return;
      }
      void startLinkChat(person.id).catch((error) => notify(profileLinkProblem(error)));
      return;
    }
    // A guest you share a group with (or, as a guest, someone in your group): a one-to-one chat
    // right away; the group vouches for the pair (owner, 6 Dec 2026).
    const direct = backend().chats;
    if (!person.connected && !existing && sharesGroup && (person.guest || guestAccount) && direct && person.id.startsWith("acct:")) {
      void direct.create(person.id).then(showChat, (error: Error) => notify(friendlyError(error, error.message)));
      return;
    }
    // People you haven't met get a message request (docs/specs/message-requests.md).
    if (!person.connected && !existing && (person.id.startsWith("acct:") || person.publicDirectory)) {
      // Guests keep the same Message button; tapping it explains why and offers sign-up.
      if (guestAccount) {
        notify(t("profile.signupForRequests"));
        guestAccount("signup");
        return;
      }
      // A normal chat with them in Chats; the first message sent there is the request.
      showChat(requestChatFor(person));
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
      ? t(contact ? "profile.closeFriendNow" : person.homeAddress ? "profile.closeFriendNowHome" : "profile.closeFriendNowNoHome", { name: first })
      : t("profile.metNow", { name: first });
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
    state.closeFriendNote = t("profile.disconnected", { name: person.name.split(" ")[0] });
  }

  /** "We've met", confirmed in the sheet: they'll be asked to confirm. */
  function sendMeetingRequest() {
    const remote = linkedChat ? backend().profileLinks?.met : backend().requestConnection;
    if (remote && person.id.startsWith("acct:")) {
      void remote(person.id).then(async () => { await pollSocial(); notify(t("profile.connectionRequestSent")); }, (error: Error) => notify(error.message));
      return;
    }
    demo.meetingRequests[person.id] = "We’ve met"; // i18n-ignore: stored request kind
    saveDemo();
    notify(t("profile.meetRequestSent", { name: person.name.split(" ")[0] }));
  }
  function withdrawMeetingRequest() {
    if (outgoingMet && backend().connectionCodes?.cancel) {
      void backend().connectionCodes!.cancel!(outgoingMet.id).then(
        () => notify(t("profile.requestWithdrawn")), (error) => notify(friendlyError(error)),
      );
      return;
    }
    delete demo.meetingRequests[person.id];
    saveDemo();
    notify(t("profile.requestWithdrawn"));
  }

  /** About me in the refined design (docs/ui/refined, `PhPerson`): interests, then the description and the details. */
  function refinedAbout() {
    const interests = visibleInterests(person, { own, publicView: publicProfile || guestSample, met: !guestSample && relationOf(person) !== "other" });
    const text = aboutText || person.tagline;
    // The line under the name in the earlier design: the boards' header has none, so it stands here.
    const line = aboutText && person.tagline !== aboutText ? person.tagline : "";
    const city = !aboutCity ? filterProfile.city && t("story.fromCity", { city: filterProfile.city })
      : person.country && !aboutCity.includes(",") ? t("story.fromCityCountry", { city: aboutCity, country: person.country }) : t("story.fromCity", { city: aboutCity });
    const gender = filterProfile.gender && filterProfile.gender.kind !== "preferNotToSay" ? filterProfile.gender.description || genderLabel(filterProfile.gender.kind) : "";
    return <div className="sc-profilepage refined-about">
      {interests.length ? <section><SectionHeader icon="sparkles">{t("interests.title")}</SectionHeader>
        <InterestChips items={interests} mine={ownMatchKeys(demo.me)} own={own} /></section> : null}
      <section><SectionHeader icon="text">{t("shell.description")}</SectionHeader>
        {line ? <p className="sc-profilepage about-text">{line}</p> : null}
        <p className={`sc-profilepage about-text${text ? "" : " muted"}`}>{text || (own ? t("story.emptyOwn") : t("story.emptyOther", { name: person.name.split(" ")[0] }))}</p>
        {[city, gender, filterProfile.languages?.join(", ")].filter(Boolean).map((line) => <p key={line} className="sc-profilepage muted">{line}</p>)}
        {!own && !publicProfile && !guestSample && relationOf(person) === "other" ? <p className="sc-profilepage muted">{t("profile.contactDetailsAfterAccept")}</p> : null}
      </section>
    </div>;
  }

  const backName = backLabel ?? t("common.people");
  function renderSection(section: string, active: boolean) {
    return (
      <div className={`sc-profilepage page-content narrow ${!contact && section === "Posts" ? "profile-posts-tab" : ""}`}>
        {contact ? (
          section === "About me" ? (
            <>
              <ProfileCards ref={active ? metHere : undefined} contact={contact} onEdit={scannedPeer ? undefined : onEdit} onDelete={onDelete} />
              {scannedPeer ? refinedAbout() : null}
            </>
          ) : scannedPeer ? (
            section === "Posts" ? <ProfilePosts key={scannedPeer} personId={scannedPeer} posts={personPosts} name={person.name} own={false} publicView={false} dummy={false} target={undefined} />
              : section === "Events" ? <EventsPage profile={{ personId: scannedPeer, items: personEvents, empty: t("profile.eventsEmpty") }} />
              : <p className="sc-profilepage empty">{t("profile.projectsEmpty")}</p>
          ) : (
            <section className="sc-profilepage panel invite-state" aria-label={t("profile.a11yTabInvite", { tab: tabLabel(section) })}>
              <span className="invite-state-icon" aria-hidden="true"><Glyph name={TAB_GLYPHS[section] ?? "posts"} size={30} /></span>
              <p className="sc-profilepage">
                {t("profile.inviteToSee", { name: contactDisplayName(contact).split(" ")[0] })}
              </p>
              {canInviteContact(contact) ? (
                <button type="button" className="button primary invite-state-action" onClick={() => inviteContact(contact)}>
                  <Glyph name="invite" size={20} />
                  {t("people.inviteName", { name: contactDisplayName(contact).split(" ")[0] })}
                </button>
              ) : null}
            </section>
          )
        ) : section === "Posts" ? (
          <ProfilePosts key={person.id} personId={person.id} posts={personPosts} name={person.name}
            own={own && !publicProfile} publicView={own && publicProfile} dummy={guestSample} target={active ? target : undefined} />
        ) : (
          <>
            {section === "About me" ? (
              <>
                {ownEditable ? <OwnAbout account={!guestAccount} nameEditor={(start) => { nameEditor.current = start; }} /> : null}
                {!own && !publicProfile && !guestSample && relationOf(person) !== "other" ? (
                  <PrivateMessengers person={person} shared={sharedEntries(person)} />
                ) : null}
                {/* Public links: what everyone sees (strangers, and your own public view). */}
                {!ownEditable && (publicProfile || relationOf(person) === "other") && aboutPerson.publicLinks?.length ? (
                  <PublicLinks links={aboutPerson.publicLinks} />
                ) : null}
                {ownEditable ? null : REFINED ? refinedAbout() : <section
                  className={["sc-profilepage", "panel stack"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <h2
                    className={["sc-profilepage"].filter(Boolean).join(" ")}
                  >
                    {own ? t("story.aboutHeading") : t("profile.aboutOtherHeading", { name: person.name.split(" ")[0] })}
                  </h2>
                  {aboutText ? (
                    <p className="sc-profilepage about-text">{aboutText}</p>
                  ) : (
                    <p className="sc-profilepage muted">{own ? t("story.emptyOwn") : t("story.emptyOther", { name: person.name.split(" ")[0] })}</p>
                  )}
                  {/* Public first, then private ones for people they've met; shared ones are highlighted (compared on this device). */}
                  <InterestChips
                    items={visibleInterests(person, { own, publicView: publicProfile || guestSample, met: !guestSample && relationOf(person) !== "other" })}
                    mine={ownMatchKeys(demo.me)}
                    own={own}
                  />
                  {filterProfile.gender && filterProfile.gender.kind !== "preferNotToSay" ? (
                    <p className="sc-profilepage">{filterProfile.gender.description || genderLabel(filterProfile.gender.kind)}</p>
                  ) : null}
                  {filterProfile.languages?.length ? <p className="sc-profilepage">{filterProfile.languages.join(", ")}</p> : null}
                  {filterProfile.city || aboutCity ? (
                    <>
                      <div className="sc-profilepage divider"></div>
                      <p className="sc-profilepage muted about-city">
                        {/* The home city (with its country) first; the People filter city only when no home city is known. */}
                        {!aboutCity ? t("story.fromCity", { city: filterProfile.city ?? "" }) : person.country && !aboutCity.includes(",") ? t("story.fromCityCountry", { city: aboutCity, country: person.country }) : t("story.fromCity", { city: aboutCity })}
                      </p>
                    </>
                  ) : null}
                  {!own && !publicProfile && !guestSample && relationOf(person) === "other" ? (
                    <p className={["sc-profilepage", "muted"].join(" ")}>
                      {t("profile.contactDetailsAfterAccept")}
                    </p>
                  ) : null}
                </section>}
                {/* The About me story after the about text: public items for everyone, private ones for connections (lib/about-story.ts). */}
                {ownEditable || guestSample ? null : (
                  <StoryView personId={person.id} label={own ? t("story.storyHeading") : t("story.storyOf", { name: person.name.split(" ")[0] })}
                    items={mergeStory(person.publicStory, connectedView && !own ? person.privateStory : [])} />
                )}
                {!own && !publicProfile && !guestSample && relationOf(person) !== "other" ? (
                  <ProfileCards ref={active ? metHere : undefined} person={person} />
                ) : null}
                {safetyActions}
              </>
            ) : (
              <>
                {section === MUTUAL_TAB && REFINED ? (
                  <PersonGrid label={t("profile.familiarFaces")} people={mutuals} note={(mutual) => metPlaceOf(mutual)?.name}
                    onOpen={(mutual) => panel ? openPanel({ kind: "profile", id: mutual.id }) : void goto(sectionHref("people", { query: { person: mutual.id, panel: `profile:${mutual.id}` } }))} />
                ) : section === MUTUAL_TAB ? (
                  <>
                    <h2
                      className={["sc-profilepage", "subheading"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("profile.familiarFaces")}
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
                    {section === "Events" ? (
                      <>
                        <EventsPage profile={{ personId: person.id, items: personEvents,
                          empty: ownEditable ? t("profile.eventsEmptyOwn") : t("profile.eventsEmpty") }} />
                        {own && !guestSample && !publicProfile ? <button type="button" className="add-fab sc-appshell profile-post-compose-fab profile-gathering-add" aria-label={t("profile.a11yCreateEvent")} onClick={() => setComposingEvent(true)}><AddGlyph /></button> : null}
                        {active && composingEvent ? <EventComposer onClose={() => setComposingEvent(false)}
                          onSaved={(id) => openPanel({ kind: "event", id }, { preserveParent: true })} /> : null}
                      </>
                    ) : (
                      <>
                        <div
                          className={["sc-profilepage", REFINED ? "project-cards" : "stack"]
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
                            <button type="button" className="add-fab sc-appshell profile-post-compose-fab profile-gathering-add" aria-label={t("profile.a11yCreateProject")} onClick={() => setComposingProject(true)}><AddGlyph /></button>
                          ) : null}
                          {active && composingProject ? (
                            <ProjectComposer onClose={() => setComposingProject(false)} onSaved={() => setProjectsRevision((n) => n + 1)} />
                          ) : null}
                          {!profileProjects.length ? (
                            <>
                              <p
                                className={["sc-profilepage", "empty"]
                                  .filter(Boolean)
                                  .join(" ")}
                              >
                                {ownEditable ? t("profile.projectsEmptyOwn") : t("profile.projectsEmpty")}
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
    );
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
            aria-label={t("profile.a11yBackTo", { label: language() === "de" ? backName : backName.toLocaleLowerCase(language()) })}
            onClick={onBack || (() => goto(sectionHref("people")))}
            className={["sc-profilepage", "back"].filter(Boolean).join(" ")}
          >
            <PaneClose />
            <Icon name={"memberBack"}></Icon>
            <span className={["sc-profilepage"].filter(Boolean).join(" ")}>
              {backName}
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
          photoConfirmed={shownConfirmation?.state === "verified"}
          lastSeen={own || contact || publicProfile || guestSample ? null : lastSeenLine(person)}
          photoConfirmation={shownConfirmation ? <PhotoConfirmation
            key={shownConfirmation.prompt ?? personId}
            confirmation={shownConfirmation}
            own={own}
            onUpdate={own && ownMediaEditable ? () => { state.mediaSheet = "picture"; } : undefined}
            context={questionContext(personId).context}
            onAnswer={profileImages?.confirmPhoto ? async (check, answer) => {
              await profileImages.confirmPhoto?.(personId, check, answer);
              const value = await profileImages.confirmation?.(personId).catch(() => null);
              setPhotoConfirmation({ person: personId, value: value ?? null });
            } : undefined}
          /> : null}
          pending={requestSent}
          pendingMessage={social.messageOutgoing.some((request) => request.personId === person.id && request.state === "pending")}
          hideMeet={!!guestAccount && !linkedChat}
          tag={guestPerson ? t("profile.guestTag") : undefined}
          onFollow={!guestPerson && !guestAccount && canShareProfile(displayPerson) ? follow : undefined}
          onAddPhone={contact && !scannedPeer ? () => {
            if (state.tab !== "About me") selectTab("About me"); // i18n-ignore: tab id
            window.setTimeout(() => window.dispatchEvent(new CustomEvent("reach-add", { detail: { id: contact.id, field: "phone" } })), 60);
          } : undefined}
          onInvite={contact && canInviteContact(contact) ? () => inviteContact(contact) : undefined}
          onMessage={!contact && !displayPerson.connected && displayPerson.messageRequests === false && !viaLink && !linkedChat ? undefined : () => message()}
          onCall={scannedPeer ? () => {
            void connectToCall(scannedPeer).then((id) => startCall(id), (error: Error) => {
              if (error.message !== "profile_required") notify(friendlyError(error, t("addContact.connectionOpenFailed")));
            });
          } : contact ? (contact.phone?.trim() ? () => { window.location.href = `tel:${contact.phone!.replace(/[^\d+]/g, "")}`; } : undefined) : otherPerson && relationOf(person) !== "other" && (!REAL_BACKEND || backend().chats) ? call : undefined}
          onMeet={sendMeetingRequest}
          onWithdraw={withdrawMeetingRequest}
          onConfirmMet={incomingMet && backend().connectionCodes ? () => {
            void backend().connectionCodes!.accept(incomingMet.id).catch((error) => notify(friendlyError(error)));
          } : undefined}
          onDeferMet={incomingMet && backend().connectionCodes ? () => {
            void backend().connectionCodes!.decline(incomingMet.id).catch((error) => notify(friendlyError(error)));
          } : undefined}
          onRemindMet={outgoingMet && backend().connectionCodes?.remind ? () => {
            void backend().connectionCodes!.remind!(outgoingMet.id).then(
              () => notify(t("profile.metReminderSent")), (error) => notify(friendlyError(error)),
            );
          } : undefined}
          onRelation={setRelation}
          onRemoveConnection={removeConnection}
          onShare={!contact && !guestSample && !own && !guestPerson && canShareProfile(displayPerson, !!guestAccount) ? () => (state.sharing = true) : undefined}
          onEditName={ownEditable ? () => {
            // The name is edited in place in About me.
            if (state.tab !== "About me") selectTab("About me"); // i18n-ignore: tab id
            requestAnimationFrame(() => requestAnimationFrame(() => nameEditor.current?.()));
          } : undefined}
          onShareOwn={ownEditable && !guestAccount ? () => openPanel({ kind: "share" }, { preserveParent: true }) : undefined}
          metPlace={REFINED && !contact ? metPlaceOf(person) : undefined}
          onReport={otherPerson ? () => (state.reporting = true) : undefined}
          metOpening={metOpening}
          onMetAt={REFINED ? () => (state.metSheet = true) : showMetHere}
          onEditPicture={mediaContact || ownMediaEditable || displayPerson.avatar ? (origin) => {
            if (mediaContact && !mediaContact.photoId) {
              contactPhotoInput.current?.click();
              return;
            }
            pictureOrigin.current = origin;
            state.mediaSheet = "picture";
          } : undefined}
          onEditBackground={mediaContact || shownBackground || (ownMediaEditable && backend().profileBackgrounds?.available())
            ? () => { pictureOrigin.current = null; state.mediaSheet = "background"; } : undefined}
          mediaEditable={!!(mediaContact || ownMediaEditable)}
        ></ProfileHeader>
        {mediaContact && !mediaContact.photoId ? <ImageFileInput hidden ref={contactPhotoInput} label={t("profile.a11yUploadContactPicture")} onChoose={setContactPhotoFile} /> : null}
        {mediaContact && contactPhotoFile ? <ContactImageCrop file={contactPhotoFile} shape="picture"
          onCancel={() => setContactPhotoFile(undefined)}
          onSave={async (photo) => {
            await backend().contacts.save({ ...draftFromContact(mediaContact), photo, photoId: undefined }, mediaContact.id);
            setContactPhotoFile(undefined);
          }} /> : null}
        {viaLink && guestAccount && !hasLocalProfile() ? (
          <p className="get-socialhub-hint">
            {tRich("profile.newHere", { button: (text) => <button type="button" className="button outline" onClick={() => guestAccount("signup")}>{text}</button> })}
          </p>
        ) : null}
        {guestPerson ? (
          <div className="sc-profilepage page-content narrow guest-card" data-guest-card>
            <h2>{t("profile.tabAbout")}</h2>
            <p>{t("profile.guestCardBody", { name: displayPerson.name })}</p>
            {safetyActions}
          </div>
        ) : null}
        {state.blockAsk ? (
          <ConfirmSheet
            title={t("profile.blockTitle", { name: person.name.split(" ")[0] })}
            body={t("profile.blockBody", { name: person.name.split(" ")[0] })}
            confirm={t("profile.block")}
            danger
            onCancel={() => (state.blockAsk = false)}
            onConfirm={() => {
              state.blockAsk = false;
              void blockFromChat(person).then(() => {
                saveDemo();
                notify(t("profile.blocked", { name: person.name.split(" ")[0] }));
              }, (error) => notify(friendlyError(error, t("profile.blockFailed"))));
            }}
          />
        ) : null}
        {state.reporting ? (
          <ReportDialog kind="profile" encrypted={false} onClose={() => (state.reporting = false)} onSend={async (reason, note) => {
            const report = backend().posts?.report;
            if (report && person.id.startsWith("acct:")) await report({ kind: "profile", id: person.id, reason, note });
            notify(t("profile.reportThanks"));
          }} />
        ) : null}
        {state.metSheet ? <MetSheet name={(contact ? contactDisplayName(contact) : person.name).split(" ")[0]} value={contact ? contact.meetingPlace : metPlaceOf(person)}
          onSave={(place) => saveMetPlace(contact ? { contact } : { person }, place)} onClose={() => (state.metSheet = false)} /> : null}
        {state.sharing ? <ProfileShareSheet person={displayPerson} onClose={() => (state.sharing = false)} /> : null}
        {state.mediaSheet ? (
          mediaContact
            ? <ContactMediaViewer contact={mediaContact} kind={state.mediaSheet} origin={pictureOrigin.current} onClose={() => (state.mediaSheet = null)} />
            : ownMediaEditable
              ? <ProfileMediaSheet kind={state.mediaSheet} origin={pictureOrigin.current} name={displayPerson.privateName || displayPerson.name} onClose={() => (state.mediaSheet = null)} />
              : readOnlyMedia ? <AvatarViewer aria-label={state.mediaSheet === "picture" ? t("profile.pictureTitle") : t("profile.backgroundTitle")}
                  origin={pictureOrigin.current} onClose={() => (state.mediaSheet = null)}
                  header={(close) => <div className="av-heading"><h2>{state.mediaSheet === "picture" ? t("profile.pictureTitle") : t("profile.backgroundTitle")}</h2>
                    <button className="button outline" type="button" onClick={close}>{t("common.close")}</button></div>}>
                  {pictureViewer && shownPictures?.length ? (
                    <ProfilePictureCarousel personId={own ? "me" : person.id} own={own} pictures={shownPictures} alt={displayPerson.name}
                      current={readOnlyMedia} onChange={setPictures}
                      onReply={!own && !contact && !blocked && !guestPerson && !(!displayPerson.connected && displayPerson.messageRequests === false && !viaLink)
                        ? replyToPicture : undefined} />
                  ) : <ProfileZoomImage key={readOnlyMedia} src={readOnlyMedia} alt={displayPerson.name} />}
                </AvatarViewer> : null
        ) : null}
        <p role="status" className="sc-profilepage sr-only">
          {state.closeFriendNote}
        </p>
        {!guestPerson && (
          <ProfileSections key={tabKey} fitTabs={!own} tabs={tabs} selected={state.tab}
            label={t("profile.a11yTabs")} title={tabLabel} icon={REFINED ? (tab) => <Lucide name={SECTION_ICONS[tab] ?? "sparkles"} size={24} stroke={2.2} /> : undefined} select={selectTab}>
            {renderSection}
          </ProfileSections>
        )}

        {state.signup ? (
          <>
            <Modal
              aria-label={t("profile.demoSignupTitle")}
              onClose={() => (state.signup = false)}
              className={["sc-profilepage", "modal"].filter(Boolean).join(" ")}
            >
              <button
                aria-label={t("profile.a11yCloseSignup")}
                onClick={() => (state.signup = false)}
                className={["sc-profilepage", "close"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"×"}
              </button>
              <h2 className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {t("profile.demoSignupTitle")}
              </h2>
              <p className={["sc-profilepage"].filter(Boolean).join(" ")}>
                {t("profile.demoSignupLead")}
              </p>
              <form
                onSubmit={demoSignup}
                className={["sc-profilepage", "form-grid"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <label className={["sc-profilepage"].filter(Boolean).join(" ")}>
                  {t("profile.nameLabel")}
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
                  {t("profile.emailLabel")}
                  <input
                    type={"email"}
                    required
                    placeholder={"you@example.test"} // i18n-ignore: example address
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
                  {t("profile.demoSignupSubmit")}
                </button>
              </form>
            </Modal>
          </>
        ) : null}
        {state.signupPeople && (
          <Modal className="sc-profilepage modal" aria-labelledby="signal-import-title" onClose={() => (state.signupPeople = false)}>
            <ContactImportFlow onboarding onClose={() => (state.signupPeople = false)} />
          </Modal>
        )}
        {state.signupInterests ? (
          <Modal className="sc-profilepage modal" aria-labelledby="profile-interests-title" onClose={() => (state.signupInterests = false)}>
            <button aria-label={t("profile.a11yCloseInterests")} onClick={() => (state.signupInterests = false)} className="sc-profilepage close">×</button>
            <ProfileInterestsStep onDone={() => { state.signupInterests = false; state.signupPeople = true; }} />
          </Modal>
        ) : null}
      </div>
    </>
  );
}

