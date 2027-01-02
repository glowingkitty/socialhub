import { billingReturnPending } from "#lib/billing";
import SummaryModelSettings from "./SummaryModelSettings";
import { startEventReminders } from "#lib/event-reminders";
import { reducedMotion } from "#lib/motion";
import { GATHERING_FIXTURES } from "#lib/backend/mode";
import SpaceComposer from "./SpaceComposer";
import AddGlyph from "./AddGlyph";
import SearchBar from "./SearchBar";

import { watchScrollActivity } from "#lib/scroll-activity";
import { congressEvents } from "#lib/conference-schedule";
import ConnectionScanSheet from "./ConnectionScanSheet";
import { sectionHasItems } from "#lib/section-items";
import LayoutMotion from '#lib/LayoutMotion';
import { flushSync } from "react-dom";
import {
  Fragment,
  useCallback,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { useStore } from "#lib/store";
import { useAction } from "#lib/react-utils";
import Modal from "#lib/Modal";
import {
  usePaneMotion,
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "../pages/page-state";
import "./AppShell.css";
import "./bars-offset.css";
import { captureLayoutMotion } from "#lib/layout-motion";
import { scrollEdges } from "#lib/scrollEdges";
import { FILTER_SECTIONS, MAP_SECTIONS, filterPanelId, floating, setMapView } from "#lib/floating";
import { sectionForUrl, sectionHref, startSection, testFlightInvite } from "#lib/navigation";
import CompactNav from "./CompactNav";
import type { Section } from "#lib/types";
import { usePage } from "#lib/router";
import { goto } from "#lib/router";
import { demo, ui, personById, notify, resetDemo, saveDemo, runToastAction } from "#lib/demo";
import { profileVisit, startProfileVisit } from "#lib/profile-share";
import { palettes } from "#lib/palettes";
import { appearance, appearanceOptions, setAppearance } from "#lib/appearance";
import LanguageSetting from "./LanguageSetting";
import { t, tRich, type MessageKey as AnyMessageKey, type MessageParams } from "#lib/i18n";
/** A message key without placeholders. */
type MessageKey = { [K in AnyMessageKey]: MessageParams[K] extends undefined ? K : never }[AnyMessageKey];
import {
  demoSettings,
  populationOptions,
  setNearbyPeople,
  setProfileCards,
} from "#lib/demo-settings";
import BottomNav from "./BottomNav";
import Icon from "./Icon";
import ViewControls from "./ViewControls";
import Lucide from "./Lucide";
import TopBar from "./TopBar";
import { REFINED } from "#lib/refined";
import { hasBlockingSurface, ViewChromeContext } from "#lib/view-chrome";
import PostDetail from "./PostDetail";
import ProjectDetail from "./ProjectDetail";
import { canViewPost } from "#lib/circles";
import ShareProfile from "./ShareProfile";
import PersonIcon from "./PersonIcon";
import NotificationBanners from "./NotificationBanner";
import NotificationAskCard from "./NotificationAskCard";
import { answerCard, dismissCard, notificationAsk } from "#lib/notification-ask-flow";
import CallLayer from "./CallLayer";
import VoiceRecordingPill from "./VoiceRecordingPill";
import VoiceMiniPlayer from "./VoiceMiniPlayer";
import CallRelaySetting from "./CallRelaySetting";
import LocalProfileSheet from "./LocalProfileSheet";
import { LegalDialog, LegalLinks, type LegalDoc } from "#lib/legal/LegalDocument";
import { learnMoreHref, openLearnMore } from "#lib/learn-more";
import RemovalRequestForm from "./RemovalRequestForm";
import { REMOVAL_REQUEST_PATH } from "#lib/report-reasons";
import { DeleteAccountDialog, ExportDialog } from "./PrivacyDialogs";
import { allowNotifications, setReplyDelay, startChatReminders } from "#lib/chat-reminders";
import { replySettings } from "#lib/reply-reminders";
import { pushState, pushSupport } from "#lib/web-push";
import { pushTest, sendTestNotification } from "#lib/push-test";
import ReminderSettings from "./ReminderSettings";
import CatchUpSettings from "./CatchUpSettings";
import NotificationTypeSettings from "./NotificationTypeSettings";
import { notificationSwitches, setNotificationSwitch } from "#lib/notification-settings";
import { ChatPhotoProtectionSetting } from "./ChatPhotoProtection";
import { BirthdayReminderSetting } from "./OwnBirthday";
import CalendarSetting from "./CalendarSetting";
import MapsAppSetting from "./MapsAppSetting";
import { prefersAppleMaps } from "#lib/chat-place";
import CalendarPrompt from "./CalendarPrompt";
import { BlockedPeople, EmailNotificationSettings, RejectedRequests } from "./ConnectionSettings";
import MessageRequestSettings from "./MessageRequestSettings";
import ReadReceiptSettings from "./ReadReceiptSettings";
import LastSeenSettings from "./LastSeenSettings";
import LockdownSetting from "./LockdownSetting";
import { LockdownNoticeHost } from "./LockdownNotice";
import CheckinSettings from "./CheckinSettings";
import PublicAudioSetting from "./PublicAudioSetting";
import ContactDiscoverySettings from "./ContactDiscoverySettings";
import SecuritySettings from "./SecuritySettings";
import ProfileLinkSettings from "./ProfileLinkSettings";
import InviteSheet from "./InviteSheet";
import ProfileLinkSheet from "./ProfileLinkSheet";
import GroupJoinSheet from "./GroupJoinSheet";
import RefinedSettings from "./refined-settings/RefinedSettings";
import SettingsMenu, { SettingsSubpage } from "./SettingsMenu";
import ReportProblem, { DiagnosticSettings } from "./Diagnostics";
import { sendDiagnosticReport } from "#lib/diagnostics/submit";
import StorageAndData from "./StorageAndData";
import ChatHistorySettings from "./ChatHistorySettings";
import BufferSettings from "./BufferSettings";
import { connectCard, noteBufferConnection } from "#lib/connect-accounts-card";
import { bufferState } from "#lib/crosspost";
import ModerationStatus from "./ModerationStatus";
import { PlansPage } from "./PlansSettings";
import { UpgradeHost } from "./UpgradeSheet";
import KeepSafeHost from "./KeepSafeHost";
import { FileLimitHost } from "./FileLimitSheet";
import { PlusSignupHost } from "./PlusSignupSheet";
import { PlusEndedHost } from "./PlusEndedSheet";
import { metPeople } from "#lib/keep-safe";
import { plusSignup } from "#lib/plus-signup";
import { startModerationNotices } from "#lib/moderation-notices";
import { openAccountSheet } from "#lib/backend/account-sheet";
import ProfilePage from "#lib/pages/ProfilePage";
import EventsPage from "#lib/pages/EventsPage";
import SpacesPage from "#lib/pages/SpacesPage";
import ChatsPage from "#lib/pages/ChatsPage";
import PeoplePage from "#lib/pages/PeoplePage";
import { panels, openPanel, closePanel, panelFromUrl, historyBackLabel, setPanelNamer, type Panel } from "#lib/panels";
import { openAuthorPosts } from "#lib/author-profile";
import { errorCode, friendlyError } from "#lib/backend/errors";
import type { ProfileReason } from "#lib/local-profile";
import { ownPostTarget } from "#lib/own-post-route";
import SocialContactDetail from "./SocialContactDetail";
import { backend, REAL_BACKEND } from "#lib/backend";
import { useGuestAccount } from "#lib/backend/guest";
import { isVisitor } from "#lib/visitor";
import { HOME } from "#lib/home/switch";
import { homePicks } from "#lib/home/picks";
import { isPopulationPersonId } from "#lib/population";
import { people as samplePeople, posts as samplePosts, events as sampleEvents, spaces as sampleSpaces } from "#lib/fixtures";
import { FILLER_MIXED, fillerPostById } from "#lib/demo-filler";
import { avatarSrc, mediaOff, PROOF_GALLERY } from "#lib/media";
// Last: its stylesheets must not move ahead of the shell's own.
import EventComposer from "./EventComposer";
type Props = {
  section: Section;
  obscured?: boolean;
} & (
  | {
      preview: true;
      children?: never;
    }
  | {
      preview?: false;
      children: ReactNode;
    }
);

const desktopPointer = "(hover: hover) and (pointer: fine)";
const shellControls = ".app-shell > :is(.app-header, .nav-position, .add-fab, .filter-fab, .map-fab, .grid-fab, .options-fab, .view-pill)";
const edgeZone = 90;
/** Back-button names of the sections (a detail opened from the section). */
const SECTION_BACK_KEYS: Record<Section, MessageKey> = {
  home: "common.home", people: "common.people", posts: "common.posts", events: "common.events", spaces: "common.spaces",
  chats: "common.chats", add_contact: "shell.sectionAddContact", profile: "common.profile",
};
/** The search field's name per section ("Search people"). */
const SECTION_SEARCH_KEYS: Record<Section, MessageKey> = {
  home: "home.search", people: "shell.searchPeople", posts: "shell.searchPosts", events: "shell.searchEvents", spaces: "shell.searchSpaces",
  chats: "shell.searchChats", add_contact: "shell.searchAddContact", profile: "shell.searchProfile",
};
const PANEL_LABEL_KEYS: Record<Panel["kind"], MessageKey> = {
  share: "a11y.shareProfile", profile: "a11y.profileDetails", contact: "a11y.contactDetails", chat: "a11y.chatDetails",
  event: "a11y.eventDetails", post: "a11y.postDetails", project: "a11y.projectDetails", space: "a11y.spaceDetails",
};

/** Watch size: the view buttons are left out (ViewControls.css), so a kept search has no magnifier. */
const noViewButtons = () => matchMedia("(max-width: 260px)").matches;

export default function AppShell({
  section,
  children,
  preview = false,
  obscured = false,
}: Props) {
  useStore();
  const ownAvatar = avatarSrc(demo.me);
  const page = usePage();
  const guestAccount = useGuestAccount();
  // Signed in to a real account (the account sheet holds sync, passkeys, devices and log out).
  const signedIn = REAL_BACKEND && !guestAccount;
  const [legalDoc, setLegalDoc] = useState<LegalDoc | null>(null);
  const [privacyDialog, setPrivacyDialog] = useState<"export" | "export-now" | "delete" | "delete-confirmed" | null>(null);
  /** Own profile and Share: a guest first chooses a username and accepts the terms. */
  async function openOwn(target: Panel, reason: ProfileReason) {
    const ensure = guestAccount ? backend().ensureIdentity : undefined;
    if (ensure) {
      try {
        await ensure(reason);
      } catch (error) {
        if (errorCode(error) !== "profile_required") notify(friendlyError(error));
        return;
      }
    }
    openPanel(target);
  }
  const state = useMutableState(() => ({
    menuOpen: false,
    /** A settings group to open with the menu ("Turn on in Settings" opens Notifications and reminders). */
    settingsGroup: null as string | null,
    /** Settings → Account and profile → Moderation status (also `/?moderation=status`). */
    moderationStatus: false,
    searchOpen: false,
    adding: false,
    composingEvent: false,
    desktop: true,
    /** The page is being moved: every bar and round button follows this. */
    moving: false,
    blockingSurface: false,
  }));
  // The top fade sits at the very top, behind the top bar's controls (the bar has no
  // background of its own), so content fades out beneath them.
  const mainEdges = useAction(scrollEdges, { mode: "window", size: 136, subtle: true });
  // The top fade starts under the sticky breadcrumb so it never washes it out.
  // The pane draws its own top fade (it slides with the pane, behind the top bar's
  // controls); this one is only the bottom fade.
  const paneEdges = useAction(scrollEdges, { mode: "element", zIndex: 74, top: false, subtle: true });
  const refs = useRef({
    pointer: null as { x: number; y: number } | null,
    previousSection: null as Section | null,
    paneNode: undefined as HTMLElement | undefined,
    previousPanel: "" as any,
    shellNode: undefined as HTMLElement | undefined,
    previousOpen: undefined as boolean | undefined,
  }).current;
  const paneMotion = usePaneMotion((node) => {
    refs.paneNode = node;
    paneEdges(node ?? null);
  });
  useLayoutEffect(() => {
    const next = section;
    let cancelled = false,
      frame = 0;
    if (refs.previousSection && refs.previousSection !== next) {
      demo.sectionScroll[refs.previousSection] = window.scrollY;
      untrack(saveDemo);
    }
    refs.previousSection = next;
    tick().then(() => {
      if (!cancelled)
        frame = requestAnimationFrame(() => {
          window.scrollTo({
            top: demo.sectionScroll[next] || 0,
            behavior: "instant",
          });
        });
    });
    return () => {
      cancelled = true;
      cancelAnimationFrame(frame);
    };
  }, [section]);

  // Chat reminders fire wherever you are in the app.
  useEffect(() => startChatReminders(), []);
  useEffect(() => startEventReminders(), []);
  // Hidden-post notices (a confirmed report): an in-app banner once, also when a push arrives.
  useEffect(() => startModerationNotices(), []);
  // A shared profile link (/u/…): open that public profile, or say it isn't available.
  useEffect(() => startProfileVisit(), []);
  useEffect(() => {
    if (profileVisit.phase === "missing") notify(profileVisit.problem || t("shell.profileUnavailable"));
    else if (profileVisit.phase === "ready" && profileVisit.problem) notify(profileVisit.problem);
  }, [profileVisit.phase]);
  useEffect(() => {
    void section;
    state.menuOpen = false;
    state.moderationStatus = false;
    state.searchOpen = false;
  }, [section]);
  // "Turn on in Settings" (notification ask, docs/specs/notification-permission.md): Settings →
  // Notifications and reminders, which says how to allow notifications for this site.
  const settingsRequest = notificationAsk.settingsRequest;
  useEffect(() => {
    if (!settingsRequest) return;
    state.settingsGroup = "notifications";
    state.menuOpen = true;
  }, [settingsRequest]);
  // The Posts connect card's "Connect accounts": Settings → Connected accounts.
  const connectRequest = connectCard.settingsRequest;
  useEffect(() => {
    if (!connectRequest) return;
    state.settingsGroup = "connected";
    state.menuOpen = true;
  }, [connectRequest]);
  // Once Buffer is connected the card is gone for good, wherever that happened.
  const bufferView = bufferState.view;
  useEffect(() => {
    if (signedIn && bufferView) noteBufferConnection(bufferView, demo.me.id);
  }, [signedIn, bufferView, demo.me.id]);
  useEffect(() => {
    if (!state.menuOpen) state.settingsGroup = null;
  }, [state.menuOpen]);
  // `/?moderation=status` (a hidden comment's notice): Settings → Account → Moderation status.
  // After the section effect above, which closes the menu.
  const moderationLink = page.url.searchParams.get("moderation");
  useEffect(() => {
    if (moderationLink !== "status") return;
    const url = new URL(window.location.href);
    url.searchParams.delete("moderation");
    window.history.replaceState(window.history.state, "", url);
    state.moderationStatus = true;
    state.menuOpen = true;
  }, [moderationLink]);
  // `/?settings=security` (a security alert, docs/specs/account-security.md): Settings → Security;
  // `privacy` from a Learn more privacy sheet (docs/specs/learn-more.md).
  const settingsLink = page.url.searchParams.get("settings");
  useEffect(() => {
    if (settingsLink !== "security" && settingsLink !== "plan" && settingsLink !== "privacy") return;
    const url = new URL(window.location.href);
    url.searchParams.delete("settings");
    window.history.replaceState(window.history.state, "", url);
    // `plan`: back from Stripe Checkout or the portal (PlansPage reads the rest of the query).
    if (plusSignup.pending) return; // PlusSignupHost finishes the purchase
    state.settingsGroup = settingsLink;
    state.menuOpen = true;
  }, [settingsLink]);
  // Back from Checkout: start-up navigation (sign-in restore, sync, the section effect above)
  // must not close Settings → Plan before it has finished the purchase.
  useEffect(() => {
    if (!signedIn || plusSignup.pending || !billingReturnPending()) return;
    state.settingsGroup = "plan";
    state.menuOpen = true;
  }, [section, signedIn]);

  useEffect(() => {
    ui.search = demo.sectionQueries[section] || "";
  }, [section]);

  const selectedPanel = panels.selected;
  const guestSampleProfile = selectedPanel?.kind === "profile" &&
    (samplePeople.some(({ id }) => id === selectedPanel.id) || isPopulationPersonId(selectedPanel.id));
  const guestSampleEvent = selectedPanel?.kind === "event" && [...sampleEvents, ...congressEvents].some(({ id }) => id === selectedPanel.id);
  const guestSampleSpace = selectedPanel?.kind === "space" && sampleSpaces.some(({ id }) => id === selectedPanel.id);
  const guestPublicEvent = REAL_BACKEND && selectedPanel?.kind === "event" &&
    demo.events.some(({ id, audience }) => id === selectedPanel.id && audience === "public");
  const guestPublicSpace = REAL_BACKEND && selectedPanel?.kind === "space" &&
    demo.spaces.some(({ id, live }) => id === selectedPanel.id && live);
  const guestSamplePost = selectedPanel?.kind === "post" && samplePosts.some(({ id, audience }) => id === selectedPanel.id && audience === "public");
  // Guests use the same own-profile and share screens as accounts; only data and actions differ.
  const guestProfile = !!guestAccount && selectedPanel?.kind === "profile" && (selectedPanel.id === "me" || selectedPanel.id.startsWith("acct:"));
  const guestConnections = guestAccount ? backend().connectionCodes : undefined;
  const openToGuest = guestProfile || guestSampleProfile || guestSampleEvent || guestSampleSpace || guestSamplePost ||
    guestPublicEvent || guestPublicSpace || (REAL_BACKEND && selectedPanel?.kind === "post") ||
    (selectedPanel?.kind === "share" && !!guestConnections) ||
    selectedPanel?.kind === "contact" || selectedPanel?.kind === "chat";
  const panel = guestAccount && !openToGuest ? null : selectedPanel;
  const parentRoutes = page.url.searchParams.getAll("from");
  const parentRoute = parentRoutes.at(-1);
  // Back goes where you came from (real history, lib/panels.ts); a deep link falls back to the
  // parent panel or the section.
  setPanelNamer((target) => {
    if (target.kind !== "profile" || target.id === "me") return undefined;
    const person = personById(target.id);
    return person?.id === target.id ? person.name : undefined;
  });
  const historyLabel = historyBackLabel();
  const detailBackLabel = historyLabel ?? (parentRoute?.startsWith("project:")
    ? t("shell.kindProjects")
    : parentRoute?.startsWith("profile:")
      ? personById(parentRoute.slice("profile:".length)).name
      : section === "profile" ? t("common.profile") : undefined);
  const sectionBackLabel = t(SECTION_BACK_KEYS[section]);
  const contactPanel =
    panel?.kind === "contact"
      ? demo.contacts.find((contact) => contact.id === panel.id)
      : undefined;

  // (A newly opened panel's scroll position: see `panelScroll` below.)


  useMount(() => {
    const media = window.matchMedia("(min-width:900px)");
    const update = () => (state.desktop = media.matches);
    update();
    media.addEventListener("change", update);
    return () => media.removeEventListener("change", update);
  });

  useEffect(() => {
    panels.selected = panelFromUrl(page.shallow?.url ?? page.url);
  }, [page.shallow?.url.href, page.url.href]);

  useMount(() => {
    const restore = () =>
      (panels.selected = panelFromUrl(new URL(location.href)));
    window.addEventListener("popstate", restore);
    return () => window.removeEventListener("popstate", restore);
  });

  useMount(() => {
    const escape = (event: KeyboardEvent) => {
      if (event.defaultPrevented) return;
      // A sheet opened from the refined settings closes itself first (its own dialog handles Escape).
      if (event.key === "Escape" && state.menuOpen && !(REFINED && document.querySelector("dialog[open]"))) {
        event.preventDefault();
        event.stopPropagation();
        state.menuOpen = false;
        return;
      }
      if (
        event.key === "Escape" &&
        panels.selected &&
        !document.querySelector("dialog[open]")
      )
        closePanel();
    };
    document.addEventListener("keydown", escape);
    return () => document.removeEventListener("keydown", escape);
  });

  const searchField = useRef<HTMLInputElement>(null);
  function closeSearch() {
    state.searchOpen = false;
    ui.search = "";
    demo.sectionQueries[section] = "";
    saveDemo();
  }

  /** Closes the refined search row without clearing it: list, grid and map stay narrowed. */
  function keepSearch() {
    if (noViewButtons()) { searchField.current?.blur(); return; }
    state.searchOpen = false;
    requestAnimationFrame(() => document.querySelector<HTMLElement>(".app-shell > .view-pill .search-fab")?.focus({ preventScroll: true }));
  }

  useLayoutEffect(() => {
    if (state.searchOpen) searchField.current?.focus({ preventScroll: true });
  }, [state.searchOpen]);

  useLayoutEffect(() => {
    function find(event: KeyboardEvent) {
      if (event.isComposing || event.defaultPrevented) return;
      if (event.key === "Escape" && state.searchOpen && !document.querySelector(":popover-open, dialog[open]")) {
        event.preventDefault();
        event.stopPropagation();
        closeSearch();
        return;
      }
      const editing = event.target instanceof Element &&
        event.target.closest("input, textarea, select, [contenteditable]:not([contenteditable=false])");
      const command = /Mac|iPad|iPhone/.test(navigator.platform) ? event.metaKey : event.ctrlKey;
      const findShortcut = command && event.key.toLowerCase() === "f" && !event.shiftKey;
      const slash = event.key === "/" && !event.ctrlKey && !event.metaKey && !editing;
      if (event.altKey || (!findShortcut && !slash) || document.querySelector("dialog[open]")) return;

      const scope = panels.selected ? document.querySelector("#context-pane") : refs.shellNode?.querySelector("main");
      const profile = scope?.querySelector<HTMLElement>("[data-profile-search]");
      if (profile) {
        event.preventDefault();
        profile.showPopover();
        profile.querySelector("input")?.focus({ preventScroll: true });
      } else if (!panels.selected && FILTER_SECTIONS.includes(section)) {
        event.preventDefault();
        const filter = document.getElementById(filterPanelId(section));
        if (filter?.matches(":popover-open")) filter.querySelector("input")?.focus({ preventScroll: true });
        else if (state.searchOpen) searchField.current?.focus({ preventScroll: true });
        else state.searchOpen = true;
      }
    }
    document.addEventListener("keydown", find, true);
    return () => document.removeEventListener("keydown", find, true);
  }, [section]);

  function scrollRootToTop() {
    if (floating.maps[section]) setMapView(section, false);
    restoreChrome();
    // Closing a full-screen map brings back the list before the browser scrolls.
    requestAnimationFrame(() => {
      if (sectionForUrl(new URL(location.href)) === section)
        window.scrollTo({ top: 0, behavior: reducedMotion() ? "instant" : "smooth" });
    });
  }

  function palette(value: string) {
    const url = new URL(window.location.href);
    url.searchParams.set("palette", value);
    goto(url.pathname + url.search + url.hash, { reset: false });
  }

  const newHere = !!guestAccount && isVisitor();
  const fabVisible = ["home", "people", "posts", "events", "spaces", "chats"].includes(section) &&
    (section !== "spaces" || REAL_BACKEND) && (section !== "events" || REAL_BACKEND || GATHERING_FIXTURES) &&
    !(section === "posts" && panel?.kind === "profile");
  const hasItems = !!guestAccount && (section === "people" || section === "posts" || section === "events" || section === "spaces")
    || sectionHasItems(section);
  const peopleProfileOpen = section === "people" && (panel?.kind === "profile" || panel?.kind === "contact");
  const listOpen = !peopleProfileOpen || (REFINED && state.desktop);
  const filterVisible = listOpen && hasItems && FILTER_SECTIONS.includes(section);
  const mapVisible = listOpen && hasItems && MAP_SECTIONS.includes(section);
  const mapOn = !!floating.maps[section];
  const hasGrid = hasItems && section === "posts";
  const gridOn = floating.postsGrid;
  const ownProfile = panel?.kind === "profile" && panel.id === "me";
  // Phones: an open pane covers the page (not the top bar, unless it is the share dialog).
  const covered = !!panel && !state.desktop;
  // Phones, a detail screen (not a chat, which has its own header row, and not Share): only the
  // back button sits top left, labelled with where it goes; the ••• menu stays on wide screens.
  const phoneDetail = covered && !!panel && panel.kind !== "chat" && panel.kind !== "share";
  const contactTaskOpen = section === "add_contact" &&
    (["contacts", "signal", "telegram"].includes(page.url.searchParams.get("import") ?? "") ||
      (!REAL_BACKEND && page.url.searchParams.get("recover") === "contacts"));
  // An open chat never hides its bars while scrolling (Marco, 29 Nov 2026: the header, the field
  // and the tab bar stay); People, Posts, Events, Spaces and profiles keep the scroll-hide.
  const canHideChrome = section !== "add_contact" && panel?.kind !== "share" && panel?.kind !== "chat" && !(state.desktop && panel);
  const blocked = obscured || state.blockingSurface || state.menuOpen || state.searchOpen || state.adding ||
    section === "add_contact" || panel?.kind === "share";
  const chromeHidden = canHideChrome && !blocked && state.moving;
  const restoreChrome = useCallback(() => {
    state.moving = false;
  }, [state]);
  const hideChrome = useCallback(() => {
    if (canHideChrome && !blocked && !hasBlockingSurface()) state.moving = true;
  }, [blocked, canHideChrome, state]);
  const collapseSectionControls = useCallback(() => {
    if (window.matchMedia(desktopPointer).matches) {
      const pointer = refs.pointer;
      if (pointer && (pointer.y < edgeZone || pointer.y >= innerHeight - edgeZone ||
        document.elementFromPoint(pointer.x, pointer.y)?.closest(shellControls))) return;
      if (document.activeElement?.matches(":focus-visible") && document.activeElement.closest(shellControls)) return;
    }
    state.moving = true;
  }, [refs, state]);
  useEffect(() => {
    const media = window.matchMedia(desktopPointer);
    const clearPointer = () => { refs.pointer = null; };
    const move = (event: PointerEvent) => {
      if (!media.matches || event.pointerType !== "mouse") {
        clearPointer();
        return;
      }
      refs.pointer = { x: event.clientX, y: event.clientY };
    };
    const leave = (event: PointerEvent) => {
      if (!event.relatedTarget) clearPointer();
    };
    const tab = (event: KeyboardEvent) => {
      if (event.key === "Tab" && media.matches && !hasBlockingSurface() &&
        state.moving) {
        // Re-enable the controls before the browser picks the next Tab stop.
        flushSync(restoreChrome);
      }
    };
    window.addEventListener("resize", clearPointer);
    window.addEventListener("pointermove", move, true);
    document.documentElement.addEventListener("pointerenter", move);
    window.addEventListener("pointerout", leave);
    window.addEventListener("blur", clearPointer);
    media.addEventListener("change", clearPointer);
    document.addEventListener("keydown", tab, true);
    return () => {
      window.removeEventListener("resize", clearPointer);
      window.removeEventListener("pointermove", move, true);
      document.documentElement.removeEventListener("pointerenter", move);
      window.removeEventListener("pointerout", leave);
      window.removeEventListener("blur", clearPointer);
      media.removeEventListener("change", clearPointer);
      document.removeEventListener("keydown", tab, true);
    };
  }, [refs, restoreChrome, state]);
  // Every newly opened panel starts at its own top and never inherits the scroll offset of the
  // panel shown before it in the same pane (owner report, 30 Nov 2026); arriving by Back
  // (browser history) restores where that panel was left. Anchored panels (an own post opened by
  // a link) scroll to their anchor afterwards, in their own effects.
  const panelScroll = useRef(new Map<string, number>()).current;
  // The section list's scroll position while no panel is open.
  const listScrollRef = useRef(0);
  const prevPanelKeyRef = useRef("");
  const noPanel = !panel;
  // A layout effect, so the listener is gone before a collapsing list fires its clamped scroll.
  useLayoutEffect(() => {
    if (!noPanel) return;
    const remember = () => { listScrollRef.current = window.scrollY; };
    // A closing pane can leave the window at a clamped position until the list is laid out.
    // Keep the captured position for the restoration effect below.
    if (!prevPanelKeyRef.current) remember();
    window.addEventListener("scroll", remember, { passive: true });
    return () => window.removeEventListener("scroll", remember);
  }, [noPanel]);
  // Back is a step down in the in-app history depth that lib/panels.ts records per entry.
  const depthRef = useRef(0);
  const panelKey = panel ? (panel.kind === "share" ? "share" : `${panel.kind}:${panel.id}`) : "";
  // Another section, panel or view starts with its bars, whatever was moving before.
  useEffect(() => { if (REFINED) restoreChrome(); }, [mapOn, panelKey, restoreChrome, section]);
  useLayoutEffect(() => {
    const pane = document.getElementById("context-pane");
    const depth = (history.state as { appDepth?: number } | null)?.appDepth ?? 0;
    const back = depth < depthRef.current;
    depthRef.current = depth;
    // The last panel closed: the list behind it comes back where it was (its layout may have
    // collapsed while the panel covered it, clamping the page scroll).
    const hadPanel = prevPanelKeyRef.current !== "";
    prevPanelKeyRef.current = panelKey;
    if (!panelKey) {
      if (!hadPanel) return;
      const top = listScrollRef.current;
      let tries = 0;
      const restore = () => {
        if (Math.abs(window.scrollY - top) <= 1 || tries++ > 30) return;
        window.scrollTo({ top, behavior: "instant" });
        listFrame = requestAnimationFrame(restore);
      };
      let listFrame = requestAnimationFrame(restore);
      // Whoever scrolls on right away is not pulled back (as in the pane below).
      const stop = () => cancelAnimationFrame(listFrame);
      window.addEventListener("wheel", stop, { passive: true });
      window.addEventListener("touchstart", stop, { passive: true });
      return () => {
        stop();
        window.removeEventListener("wheel", stop);
        window.removeEventListener("touchstart", stop);
      };
    }
    if (!pane) return;
    // An own post opened by a link scrolls to its anchor in its own effect.
    const target = back || history.state?.tabPaneOwner ? panelScroll.get(panelKey) ?? 0 : ownPostTarget(page.url) ? pane.scrollTop : 0;
    pane.scrollTop = target;
    // The panel's content may still be filling in (a freshly mounted pane is short at first):
    // keep restoring for a few frames until it is tall enough, unless the user scrolls first.
    let frames = 0;
    let frame = 0;
    const settle = () => {
      if (pane.scrollTop === target || frames++ > 30) return;
      pane.scrollTop = target;
      frame = requestAnimationFrame(settle);
    };
    if (target) frame = requestAnimationFrame(settle);
    const save = () => { panelScroll.set(panelKey, pane.scrollTop); };
    const stop = () => cancelAnimationFrame(frame);
    pane.addEventListener("scroll", save, { passive: true });
    pane.addEventListener("wheel", stop, { passive: true });
    pane.addEventListener("touchstart", stop, { passive: true });
    return () => {
      cancelAnimationFrame(frame);
      pane.removeEventListener("scroll", save);
      pane.removeEventListener("wheel", stop);
      pane.removeEventListener("touchstart", stop);
    };
  }, [panelKey, panelScroll]);
  useEffect(() => {
    if (!covered || !canHideChrome || blocked) return;
    const pane = document.getElementById("context-pane");
    if (pane) return watchScrollActivity(pane, hideChrome, restoreChrome);
  }, [covered, canHideChrome, blocked, panelKey, hideChrome, restoreChrome]);
  // The refined list, once for all its bars and buttons. An opened map moves the page to itself and keeps them.
  const listMoves = REFINED && !covered && !blocked && !(mapVisible && mapOn);
  useLayoutEffect(() => {
    if (listMoves) return watchScrollActivity(window, collapseSectionControls, restoreChrome);
  }, [listMoves, section, collapseSectionControls, restoreChrome]);
  useLayoutEffect(restoreChrome, [section, panel?.kind, panel && "id" in panel ? panel.id : null, blocked, canHideChrome, restoreChrome]);
  useEffect(() => {
    const update = () => {
      state.blockingSurface = hasBlockingSurface();
    };
    const afterBlur = () => queueMicrotask(update);
    const observer = new MutationObserver(update);
    observer.observe(document.body, { subtree: true, attributes: true, attributeFilter: ["open"] });
    document.addEventListener("focusin", update);
    document.addEventListener("focusout", afterBlur);
    document.addEventListener("toggle", update, true);
    update();
    return () => {
      observer.disconnect();
      document.removeEventListener("focusin", update);
      document.removeEventListener("focusout", afterBlur);
      document.removeEventListener("toggle", update, true);
    };
  }, [state]);

  function add() {
    if (guestAccount && section !== "home" && section !== "people" && section !== "chats") {
      guestAccount("signup");
      return;
    }
    if (section === "home" || section === "people")
      goto(sectionHref("add_contact", { preservePanel: false }));
    else if (section === "posts")
      goto(sectionHref("posts", { query: { compose: "1" } }));
    else if (section === "chats")
      goto(sectionHref("chats", { query: { new: "1" } }));
    else if (section === "events") state.composingEvent = true;
    else if (section === "spaces" && backend().spaces) state.adding = true;
  }

  return (
    <ViewChromeContext.Provider value={{ canHide: canHideChrome, blocked, hidden: chromeHidden, moving: state.moving && !blocked, hide: hideChrome, restore: restoreChrome }}>
    <LayoutMotion open={!!panel} root={()=>refs.shellNode}>
      <div
        inert={obscured || undefined}
        aria-hidden={obscured || undefined}
        data-chrome-hidden={chromeHidden || undefined}
        data-section={section}
        className={[
          "sc-appshell",
          "app-shell",
          guestAccount ? "guest-shell" : "",
          !!panel ? "context-open" : "",
          // Viewing a detail keeps the global top bar usable above it on phones.
          panel && panel.kind !== "share" ? "detail-pane-open" : "",
          panel?.kind === "chat" ? "chat-pane-open" : "",
          section === "add_contact" ? "detail-open" : "",
          contactTaskOpen ? "signal-task" : "",
          section === "events" || section === "spaces" ? "map-section" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        ref={(node) => {
          refs.shellNode = node ?? undefined;
        }}
      >
        <div
          inert={covered || undefined}
          className={["sc-appshell", "compact-header"]
            .filter(Boolean)
            .join(" ")}
        >
          <CompactNav
            active={section}
            palette={ui.palette}
            scrollRootToTop={scrollRootToTop}
            onMenu={() => (state.menuOpen = !state.menuOpen)}
            onShare={() => void openOwn({ kind: "share" }, "share")}
          ></CompactNav>
        </div>
        {REFINED ? <TopBar
          landing={HOME ? newHere && section === "home" && !ui.search && !homePicks.list.length : !!guestAccount && section === "people"}
          onLogIn={newHere && section === startSection ? () => guestAccount?.("login") : undefined}
          hidden={chromeHidden}
          inert={chromeHidden || (covered && panel?.kind === "share")}
          menuOpen={state.menuOpen}
          back={HOME && section === "posts" && !panel ? { label: t("common.home"), onBack: () => goto(sectionHref("home", { preservePanel: false })) } : undefined}
          onMenu={phoneDetail ? undefined : () => (state.menuOpen = !state.menuOpen)}
          onShare={() => void openOwn({ kind: "share" }, "share")}
          shareOpen={panel?.kind === "share"}
          ownProfile={ownProfile}
          onProfile={() => void openOwn({ kind: "profile", id: "me" }, "profile")}
          avatar={ownAvatar}
        >
          {!panel && section === "people" && !guestAccount ? (
            <a className="sc-appshell beta-link" href={testFlightInvite}>
              <strong>{t("shell.betaBrand")}</strong><span>{t("shell.tryIphoneBeta")}</span>
            </a>
          ) : null}
        </TopBar> : <header
          aria-hidden={chromeHidden || undefined}
          inert={chromeHidden || (covered && panel?.kind === "share") || undefined}
          className={["sc-appshell", "app-header"].filter(Boolean).join(" ")}
        >
          <div
            className={["sc-appshell", "header-left"].filter(Boolean).join(" ")}
          >
            <button
              aria-label={t("a11y.openMenu")}
              aria-expanded={state.menuOpen}
              hidden={phoneDetail || undefined}
              onClick={() => (state.menuOpen = !state.menuOpen)}
              className={["sc-appshell", "utility more-toggle"]
                .filter(Boolean)
                .join(" ")}
            >
              <Icon name={"more"}></Icon>
            </button>
            <div
              className={["sc-appshell", "desktop-utilities"]
                .filter(Boolean)
                .join(" ")}
            >
              <button
                aria-label={t("a11y.openSettings")}
                aria-expanded={state.menuOpen}
                onClick={() => (state.menuOpen = !state.menuOpen)}
                className={["sc-appshell", "utility"].filter(Boolean).join(" ")}
              >
                <Icon name={"settings"}></Icon>
              </button>
              <button
                aria-label={t("shell.searchThisSection")}
                aria-expanded={state.searchOpen}
                onClick={() => {
                  state.searchOpen = !state.searchOpen;
                }}
                className={["sc-appshell", "utility"].filter(Boolean).join(" ")}
              >
                <Icon name={"search"}></Icon>
              </button>
            </div>
            {/* Learn more (docs/specs/learn-more.md): the explainer opens only from here (and the
                guest screen, Settings → About), as a layer over the current screen. */}
            <button
              aria-label={t("shell.moreInfo")}
              title={t("shell.moreInfo")}
              hidden={phoneDetail || undefined}
              onClick={openLearnMore}
              data-testid="more-info"
              className={["sc-appshell", "utility more-info"].filter(Boolean).join(" ")}
            >
              <svg viewBox="0 0 24 24" width="24" height="24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
                <circle cx="12" cy="12" r="9" /><path d="M12 11v5.5" /><circle cx="12" cy="7.6" r=".6" fill="currentColor" />
              </svg>
            </button>
          </div>
          {!panel && section === "people" ? (
            <a className="sc-appshell beta-link" href={testFlightInvite}>
              <strong>{t("shell.betaBrand")}</strong><span>{t("shell.tryIphoneBeta")}</span>
            </a>
          ) : null}
          {/* Own profile: the photo shrinks and fades out and Share widens with its label
              (reversed on leaving); other profiles keep the normal top bar. */}
          <div
            className={["sc-appshell", "header-right"]
              .filter(Boolean)
              .join(" ")}
            data-own-profile={ownProfile || undefined}
          >
            {panel?.kind !== "space" && panel?.kind !== "event" && <button
              aria-label={t("a11y.shareProfile")}
              aria-expanded={panel?.kind === "share"}
              aria-hidden={(ownProfile && state.desktop) || undefined}
              inert={(ownProfile && state.desktop) || undefined}
              aria-controls={"context-pane"}
              onClick={() => void openOwn({ kind: "share" }, "share")}
              className={["sc-appshell", "utility share"]
                .filter(Boolean)
                .join(" ")}
            >
              <Icon name={"share"}></Icon>
              <span className="sc-appshell share-label" aria-hidden="true">
                {t("common.share")}
              </span>
            </button>}
            <button
              aria-label={t("a11y.ownProfile")}
              aria-expanded={ownProfile}
              aria-hidden={ownProfile || undefined}
              tabIndex={ownProfile ? -1 : undefined}
              onClick={() => void openOwn({ kind: "profile", id: "me" }, "profile")}
              className={["sc-appshell", "my-profile", ownAvatar ? "" : "no-photo"]
                .filter(Boolean)
                .join(" ")}
            >
              {/* Own photo, else the generated avatar of this device's identity; the person
                  glyph only before an identity exists. */}
              {ownAvatar ? (
                <img
                  src={ownAvatar}
                  alt={""}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                />
              ) : (
                <span className="sc-appshell profile-icon" data-testid="profile-person-icon">
                  <PersonIcon />
                </span>
              )}
            </button>
          </div>
        </header>}
        {state.menuOpen && REFINED ? <RefinedSettings key={`settings-${settingsRequest}`} signedIn={signedIn} guestAccount={guestAccount} avatar={ownAvatar}
          initialOpen={state.settingsGroup} moderation={state.moderationStatus} onModerationShown={() => { state.moderationStatus = false; }}
          onClose={() => { state.menuOpen = false; }} onSearch={() => { state.searchOpen = !state.searchOpen; }}
          onProfile={() => void openOwn({ kind: "profile", id: "me" }, "profile")} onPalette={palette} onLegal={setLegalDoc} onPrivacyDialog={setPrivacyDialog} />
        : state.menuOpen ? (
          <>
            <div className="settings-backdrop" aria-hidden="true" />
            <SettingsMenu
              key={`settings-${settingsRequest}`}
              className="sc-appshell menu"
              initialOpen={state.moderationStatus ? "account" : state.settingsGroup}
              onClose={() => (state.menuOpen = false)}
              groups={[
                { id: "report-problem", label: t("settings.reportProblem"), icon: "removal", content: <ReportProblem send={sendDiagnosticReport} /> },
                {
                  id: "account", label: t("settings.groupAccount"), icon: "account",
                  content: <SettingsSubpage initial={state.moderationStatus} onShown={() => { state.moderationStatus = false; }}>{(moderation, setModeration) => moderation
                    ? <div className="sc-appshell moderation-page" role="group" aria-label={t("settings.moderationStatus")} data-settings-subpage="moderation">
                      <button type="button" className="sc-appshell menu-item" onClick={() => setModeration(false)}>{t("settings.backToAccount")}</button>
                      <h3 className="sc-appshell">{t("settings.moderationStatus")}</h3>
                      <ModerationStatus onNavigate={() => { state.menuOpen = false; }} />
                    </div> : <>
                    {guestAccount ? <button type="button" className="sc-appshell menu-item" onClick={() => {
                      state.menuOpen = false;
                      guestAccount("login");
                    }}>{t("settings.logIn")}</button> : null}
                    <button type="button" className="sc-appshell menu-item" onClick={() => {
                      state.menuOpen = false;
                      void openOwn({ kind: "profile", id: "me" }, "profile");
                    }}>{t("settings.editProfile")}</button>
                    {/* The username lives here; the profile is edited in place (owner request, 5 Dec 2026). */}
                    {signedIn && demo.me.handle ? <p className="sc-appshell menu-note" data-settings-username>
                      {tRich("settings.usernameNote", {
                        handle: demo.me.handle.startsWith("@") ? demo.me.handle : `@${demo.me.handle}`,
                        b: (c) => <strong>{c}</strong>,
                        small: (c) => <small>{c}</small>,
                      })}</p> : null}
                    {signedIn ? <button type="button" className="sc-appshell menu-item" onClick={() => { state.menuOpen = false; openAccountSheet(); }}>
                      {t("settings.accountSyncLogout")}</button> : null}
                    {/* Strikes are private: only here, never on posts, the profile or the composer. */}
                    {!guestAccount && backend().posts.moderation ? <button type="button" className="sc-appshell menu-item" data-moderation-status
                      onClick={() => setModeration(true)}>{t("settings.moderationStatus")}</button> : null}
                  </>}</SettingsSubpage>,
                },
                // Billing (docs/specs/subscriptions.md "Payments"): accounts only. The id stays
                // `plan`: Stripe's return URLs open `?settings=plan`.
                ...(backend().billing ? [{
                  id: "plan", label: t("billing.groupBilling"), icon: "plan" as const,
                  content: <PlansPage />,
                }] : []),
                {
                  id: "privacy", label: t("settings.groupPrivacy"), icon: "privacy",
                  content: <SettingsSubpage>{(diagnostics, setDiagnostics) => diagnostics ? <>
                    <button type="button" className="sc-appshell menu-item" onClick={() => setDiagnostics(false)}>{t("settings.groupPrivacy")}</button>
                    <h3>{t("settings.diagnostics")}</h3>
                    <DiagnosticSettings />
                  </> : <>
                    <LockdownSetting />
                    <button type="button" className="sc-appshell menu-item" onClick={() => setDiagnostics(true)}>{t("settings.diagnostics")}</button>
                    {signedIn ? <button type="button" className="sc-appshell menu-item" onClick={() => { state.menuOpen = false; openAccountSheet(); }}>
                      {t("settings.passkeysDevices")}</button> : null}
                    <p className="sc-appshell">{t("settings.encryptedNote")}</p>
                    <ChatPhotoProtectionSetting />
                    <CallRelaySetting onChange={(value) => void import("#lib/calls/real").then(({ setAlwaysRelay }) => setAlwaysRelay(value))} />
                    <RejectedRequests />
                    <BlockedPeople />
                    <ProfileLinkSettings />
                    <MessageRequestSettings />
                    <ReadReceiptSettings />
                    <LastSeenSettings />
                    {signedIn || !REAL_BACKEND ? <CheckinSettings /> : null}
                    <PublicAudioSetting />
                    {signedIn ? <ContactDiscoverySettings /> : null}
                  </>}</SettingsSubpage>,
                },
                {
                  id: "security", label: t("settings.groupSecurity"), icon: "security",
                  content: <SecuritySettings security={backend().security} />,
                },
                {
                  id: "notifications", label: t("settings.groupNotifications"), icon: "notifications",
                  content: <>
              <ReminderSettings
                delayMinutes={replySettings.delayMinutes}
                support={pushSupport()}
                permission={pushState.permission}
                mode={!REAL_BACKEND ? "demo" : backend().reminders?.available() ? "account" : "guest"}
                subscribed={pushState.subscribed}
                onDelay={(minutes) => void setReplyDelay(minutes).catch((error: Error) => notify(friendlyError(error, t("settings.reminderSaveFailed"))))}
                onAllow={() => void allowNotifications()}
                test={pushTest.view}
                onTest={() => {
                  pushTest.view = { state: "sending" };
                  void sendTestNotification().then((view) => { pushTest.view = view; });
                }}
              />
              <CatchUpSettings />
              <BirthdayReminderSetting />
              <CalendarSetting />
              <NotificationTypeSettings
                switches={notificationSwitches.value}
                mode={!REAL_BACKEND ? "demo" : backend().reminders?.available() ? "account" : "guest"}
                error={notificationSwitches.error}
                onChange={(id, on) => void setNotificationSwitch(id, on)}
              />
              {pushState.permission === "denied" ? (
                <p className="sc-appshell call-notice" data-notification-help>
                  {t("settings.notificationsBlocked")}
                </p>
              ) : null}
              <p className="sc-appshell call-notice">{t("settings.callsNotificationNote")}</p>
              <EmailNotificationSettings />
                  </>,
                },
                {
                  // Cross-posting public posts through the account's Buffer (docs/specs/crossposting.md).
                  id: "connected", label: t("settings.groupConnected"), icon: "connected",
                  content: <BufferSettings account={signedIn} />,
                },
                {
                  id: "appearance", label: t("settings.groupAppearance"), icon: "appearance",
                  content: <>
              <LanguageSetting />
              {prefersAppleMaps() ? <MapsAppSetting /> : null}
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {t("settings.appearance")}
                <select
                  aria-label={t("settings.appearance")}
                  value={appearance.preference}
                  onChange={(e) => setAppearance(e.currentTarget.value)}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                >
                  {appearanceOptions.map((option, __index) => (
                    <Fragment key={__index}>
                      <option
                        value={option.value}
                        className={["sc-appshell"].filter(Boolean).join(" ")}
                      >
                        {t(option.labelKey)}
                      </option>
                    </Fragment>
                  ))}
                </select>
              </label>
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {t("settings.colorPalette")}
                <select
                  aria-label={t("settings.colorPalette")}
                  value={ui.palette}
                  onChange={(e) => palette(e.currentTarget.value)}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                >
                  {palettes.map((p, __index) => (
                    <Fragment key={__index}>
                      <option
                        value={p.id}
                        className={["sc-appshell"].filter(Boolean).join(" ")}
                      >
                        {t(p.nameKey)}
                      </option>
                    </Fragment>
                  ))}
                </select>
              </label>
              <div
                className={["sc-appshell", "swatches"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {palettes.map((p, __index) => (
                  <Fragment key={__index}>
                    <button
                      title={t(p.descriptionKey)}
                      aria-label={t("settings.usePalette", { name: t(p.nameKey) })}
                      onClick={() => palette(p.id)}
                      style={{ background: p.swatch }}
                      className={[
                        "sc-appshell",
                        ui.palette === p.id ? "chosen" : "",
                      ]
                        .filter(Boolean)
                        .join(" ")}
                    ></button>
                  </Fragment>
                ))}
              </div>
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {t("settings.peopleCardStyle")}
                <select
                  aria-label={t("settings.peopleCardStyle")}
                  value={demoSettings.profileCards}
                  onChange={(e) => setProfileCards(e.currentTarget.value)}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                >
                  <option
                    value={"background"}
                    className={["sc-appshell"].filter(Boolean).join(" ")}
                  >
                    {t("settings.cardBackgroundPortrait")}
                  </option>
                  <option
                    value={"portrait"}
                    className={["sc-appshell"].filter(Boolean).join(" ")}
                  >
                    {t("settings.cardFullPortrait")}
                  </option>
                </select>
              </label>
                  </>,
                },
                { id: "ai", label: t("settings.groupAi"), icon: "ai", content: <SummaryModelSettings /> },
                {
                  // Auto-download and what this browser keeps (docs/specs/media-sync.md).
                  id: "storage", label: t("settings.groupStorage"), icon: "storage",
                  content: <StorageAndData />,
                },
                {
                  // Chat history backups, restores and new devices (docs/specs/chat-history.md).
                  id: "backups", label: t("settings.backups"), icon: "backups",
                  content: <ChatHistorySettings history={backend().history} />,
                },
                {
                  id: "data", label: t("settings.groupData"), icon: "data",
                  content: <>
                    <button type="button" className="sc-appshell menu-item" onClick={() => { state.menuOpen = false; setPrivacyDialog("export"); }}>{t("settings.exportMyData")}</button>
              <a
                href={sectionHref("add_contact", {
                  palette: ui.palette,
                  url: page.url,
                  preservePanel: false,
                })}
                onClick={() => { state.menuOpen = false; }}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {t("settings.addContact")}{" "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"+"}
                </span>
              </a>
              {!REAL_BACKEND && (
                <>
                  <a href={sectionHref("add_contact", { url: page.url, preservePanel: false, query: { recover: "contacts" } })}
                    className="sc-appshell menu-item" onClick={() => { state.menuOpen = false; }}>{t("settings.contactRecovery")}</a>
                </>
              )}
                  </>,
                },
                {
                  id: "legal", label: t("settings.groupLegal"), icon: "legal",
                  content: <LegalLinks className="sc-appshell menu-legal" onOpen={setLegalDoc} />,
                },
                {
                  // DSA Art. 16 notice form, also public at /removal-request (no account needed).
                  id: "removal", label: t("settings.groupRemoval"), icon: "removal",
                  content: <>
                    <p className="sc-appshell settings-note">{tRich("settings.removalNote", { address: `${location.host}${REMOVAL_REQUEST_PATH}`, link: (c) => <a href={REMOVAL_REQUEST_PATH}>{c}</a> })}</p>
                    <RemovalRequestForm submit={(request) => backend().removalRequest(request)} />
                  </>,
                },
                {
                  id: "about", label: t("settings.groupAbout"), icon: "about",
                  content: <>
                    <p className="sc-appshell">{t("settings.aboutText")}</p>
                    <p className="sc-appshell"><a href={learnMoreHref()} onClick={(event) => { event.preventDefault(); state.menuOpen = false; openLearnMore(); }}>{t("settings.learnMoreLink")}</a></p>
              {!REAL_BACKEND && <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {t("settings.samplePopulation")}
                <select
                  aria-label={t("settings.samplePopulation")}
                  value={demoSettings.nearbyPeople}
                  onChange={(e) => setNearbyPeople(e.currentTarget.value)}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                >
                  {populationOptions.map((count, __index) => (
                    <Fragment key={__index}>
                      <option
                        value={count}
                        className={["sc-appshell"].filter(Boolean).join(" ")}
                      >
                        {t("settings.populationCount", { count })}
                      </option>
                    </Fragment>
                  ))}
                </select>
              </label>}
              <button
                onClick={() => {
                  state.searchOpen = !state.searchOpen;
                  state.menuOpen = false;
                }}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {t("shell.searchThisSection")}{" "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"⌕"}
                </span>
              </button>
              <a
                href={"/dev/artboards"}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {t("settings.artboardExplorer")}{" "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"↗"}
                </span>
              </a>
              <a
                href={`/dev/preview?palette=${ui.palette}`}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {t("settings.componentLibrary")}{" "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"↗"}
                </span>
              </a>
              {/* The recorded walkthroughs show the demo photos, so they go with them (media-off mode). */}
              {PROOF_GALLERY && !mediaOff ? (
                <a
                  href={PROOF_GALLERY}
                  className={["sc-appshell", "menu-item"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {t("settings.watchWalkthroughs")}{" "}
                  <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                    {"↗"}
                  </span>
                </a>
              ) : null}
              {!REAL_BACKEND ? <>
              <button
                onClick={() => {
                  void resetDemo().then(() => { state.menuOpen = false; },
                    () => notify(t("settings.resetFailed")));
                }}
                className={["sc-appshell", "menu-item reset"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {t("settings.resetDemo")}
              </button>
              <p className={["sc-appshell"].filter(Boolean).join(" ")}>
                {t("settings.resetNote")}
              </p>
              </> : null}
                  </>,
                },
                { id: "delete", label: t("settings.groupDelete"), icon: "delete", danger: true, onSelect: () => { state.menuOpen = false; setPrivacyDialog("delete"); } },
              ]}
            />
          </>
        ) : null}
        {/* A kept search (Enter, reload, another section) leaves the row closed: the magnifier shows it and opens it again.
            At watch size, which has no magnifier, the row stays. */}
        {REFINED && (state.searchOpen || (listOpen && !!ui.search && noViewButtons())) ? (
          <SearchBar inputRef={searchField} label={t(SECTION_SEARCH_KEYS[section])} value={ui.search} results={floating.resultCounts[section]}
            filterId={filterVisible ? filterPanelId(section) : undefined} onClose={closeSearch} onDone={keepSearch}
            onChange={(value) => { ui.search = value; demo.sectionQueries[section] = value; saveDemo(); }} />
        ) : state.searchOpen ? (
          <>
            <div
              className={["sc-appshell", "global-search"]
                .filter(Boolean)
                .join(" ")}
            >
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                <span
                  className={["sc-appshell", "sr-only"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {t(SECTION_SEARCH_KEYS[section])}
                </span>
                <input
                  ref={searchField}
                  // i18n-ignore: the translated search label plus an ellipsis
                  placeholder={`${t(SECTION_SEARCH_KEYS[section])}…`}
                  aria-label={t(SECTION_SEARCH_KEYS[section])}
                  value={ui.search}
                  onChange={(event) => {
                    ui.search = event.currentTarget.value;
                    demo.sectionQueries[section] = event.currentTarget.value;
                    saveDemo();
                  }}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                />
              </label>
              <button
                aria-label={t("a11y.closeSearch")}
                onClick={() => {
                  closeSearch();
                }}
                className={["sc-appshell"].filter(Boolean).join(" ")}
              >
                {"×"}
              </button>
              {ui.search.trim() && floating.resultCounts[section] !== undefined ? (
                <p className="global-search-status" role="status">
                  {floating.resultCounts[section] === 0 ? t("shell.noResults") :
                    t("shell.resultCount", { count: floating.resultCounts[section]! })}
                </p>
              ) : null}
            </div>
          </>
        ) : null}
        <main
          inert={covered || undefined}
          id={"main-content"}
          className={["sc-appshell", "shell-stage"].filter(Boolean).join(" ")}
          ref={mainEdges}
        >
          {preview ? (
            <>
              <PeoplePage inShell></PeoplePage>
            </>
          ) : (
            <>{children}</>
          )}
        </main>
        <div
          aria-hidden={chromeHidden || undefined}
          inert={chromeHidden || (covered && panel?.kind === "share") || undefined}
          onClickCapture={REFINED ? () => { state.menuOpen = false; } : undefined}
          className={["sc-appshell", "nav-position"].filter(Boolean).join(" ")}
        >
          <VoiceMiniPlayer />
          <BottomNav active={REFINED && state.menuOpen ? null : section} palette={ui.palette} scrollRootToTop={scrollRootToTop} />
        </div>
        {(filterVisible || mapVisible) && <ViewControls
          filterId={filterPanelId(section)}
          filterVisible={filterVisible}
          mapVisible={mapVisible}
          mapOn={mapVisible && mapOn}
          gridOn={gridOn}
          sectionCollapse={{ collapsed: state.moving, collapse: collapseSectionControls, restore: restoreChrome }}
          inert={covered}
          search={ui.search}
          onSearch={REFINED && filterVisible ? () => { state.searchOpen = !state.searchOpen; } : undefined}
          onMap={() => setMapView(section, !mapOn)}
          onGrid={hasGrid ? () => {
            floating.postsGrid = !gridOn;
            setMapView(section, false);
          } : undefined}
        />}
        <button
          aria-label={
            section === "posts"
              ? t("a11y.createPost")
              : section === "events"
                ? t("shell.addEvent")
                : section === "spaces"
                  ? t("shell.addSpace")
                  : section === "chats"
                    ? t("a11y.startNewChat")
                    : t("a11y.addContact")
          }
          aria-hidden={!fabVisible || undefined}
          inert={!fabVisible || covered}
          tabIndex={fabVisible ? undefined : -1}
          onClick={add}
          aria-haspopup={section === "home" || section === "people" ? "dialog" : undefined}
          className={["sc-appshell", "add-fab", fabVisible ? "" : "fab-hidden"].filter(Boolean).join(" ")}
        >
          {REFINED ? <Lucide name="plus" size={26} /> : <AddGlyph />}
        </button>
        <NotificationBanners />
        {notificationAsk.card ? (
          <NotificationAskCard kind={notificationAsk.card.kind} title={notificationAsk.card.title} body={notificationAsk.card.body}
            primaryLabel={notificationAsk.card.primaryLabel} onPrimary={answerCard} onDismiss={dismissCard} />
        ) : null}
        <InviteSheet />
        <GroupJoinSheet />
        <ProfileLinkSheet />
        <CallLayer />
        <VoiceRecordingPill />
        <ConnectionScanSheet />
        <LocalProfileSheet />
        {legalDoc ? <LegalDialog doc={legalDoc} onClose={() => setLegalDoc(null)} /> : null}
        {privacyDialog === "export" || privacyDialog === "export-now" ? (
          <ExportDialog backend={backend().privacy} auto={privacyDialog === "export-now"} onClose={() => setPrivacyDialog(null)} />
        ) : null}
        {privacyDialog === "delete" || privacyDialog === "delete-confirmed" ? (
          <DeleteAccountDialog confirmed={privacyDialog === "delete-confirmed"} backend={backend().privacy} onClose={() => setPrivacyDialog(null)} onExport={() => setPrivacyDialog("export-now")} />
        ) : null}
        <CalendarPrompt />
        <LockdownNoticeHost />
        {ui.toast ? (
          <>
            <div
              role={"status"}
              className={["sc-appshell", "toast"].filter(Boolean).join(" ")}
            >
              {ui.toast}
              {ui.toastActionLabel ? (
                <button type="button" className="sc-appshell toast-action" onClick={runToastAction}>
                  {ui.toastActionLabel}
                </button>
              ) : null}
            </div>
          </>
        ) : null}
      </div>
      {panel ? (
        <>
          <aside
            key={panel.kind !== "share" && (parentRoute || panel.kind === "post" || panel.kind === "project") ? `${panel.kind}:${panel.id}` : "pane"}
            id={"context-pane"}
            data-pinch-close={["profile", "contact", "event", "space", "chat"].includes(panel.kind) || undefined}
            data-panel-depth={parentRoutes.length + 1}
            role={"region"}
            aria-label={t(PANEL_LABEL_KEYS[panel.kind])}
            className={[
              "sc-appshell",
              "context-pane",
              panel.kind === "profile" ? "profile-pane" : "",
              panel.kind === "share" ? "share-dialog" : "",
              panel.kind === "chat" ? "chat-pane" : "",
            ]
              .filter(Boolean)
              .join(" ")}
            ref={paneMotion}
          >
            {/* Desktop, own profile: the top bar's photo and Share leave the left column and a
                single Share button sits at the panel's top right instead. The refined bar stays as it is. */}
            {ownProfile && state.desktop && !REFINED ? (
              <div className="sc-appshell pane-share-wrap">
                <button
                  className="sc-appshell pane-share"
                  aria-label={t("a11y.shareProfile")}
                  onClick={() => void openOwn({ kind: "share" }, "share")}
                >
                  <Icon name={"share"}></Icon>
                  <span aria-hidden="true">{t("common.share")}</span>
                </button>
              </div>
            ) : null}
            {panel.kind === "contact" ? (
              contactPanel ? (
                <Fragment key={contactPanel.id}>
                  <SocialContactDetail
                    contact={contactPanel}
                    backLabel={detailBackLabel ?? sectionBackLabel}
                    onBack={closePanel}
                    onEdit={() => goto(sectionHref("add_contact", { preservePanel: false, query: { edit: contactPanel.id } }))}
                    onDelete={() => {
                      const data = backend();
                      void data.contacts.remove(contactPanel.id).then(
                        () => notify(data.deletedWhere === "from your account" ? t("shell.contactDeletedAccount") : t("shell.contactDeletedBrowser")),
                        (error: Error) => notify(t("shell.contactDeleteFailed", { error: error.message })),
                      );
                      closePanel();
                    }}
                  />
                </Fragment>
              ) : (
                <div className={["sc-appshell", "missing-contact"].join(" ")}>
                  <p>{t("shell.contactNotSaved")}</p>
                  <button className="button" onClick={closePanel}>
                    {t("common.close")}
                  </button>
                </div>
              )
            ) : panel.kind === "share" ? (
              <>
                <ShareProfile onClose={closePanel} backLabel={historyLabel ?? sectionBackLabel}></ShareProfile>
              </>
            ) : (
              <>
                {panel.kind === "profile" ? (
                  <>
                    <Fragment key={panel.id}>
                      <ProfilePage
                        personId={panel.id}
                        guestSample={FILLER_MIXED && guestSampleProfile}
                        backLabel={detailBackLabel ?? sectionBackLabel}
                        panel
                        onBack={closePanel}
                      ></ProfilePage>
                    </Fragment>
                  </>
                ) : (
                  <>
                    {panel.kind === "post" ? (
                      <PostDetail key={panel.id} id={panel.id}
                        post={(guestAccount ? undefined : demo.posts.find((post) => post.id === panel.id && canViewPost(post, personById(post.authorId), demo.me.id))) ?? fillerPostById(panel.id)}
                        backLabel={detailBackLabel}
                        onBack={closePanel}
                        onAuthor={(id) => void openAuthorPosts(id, { preserveParent: true })}
                      />
                    ) : panel.kind === "event" ? (
                      <>
                        <EventsPage
                          initialSelectedId={panel.id}
                          backLabel={detailBackLabel}
                          panel
                          onClose={closePanel}
                        ></EventsPage>
                      </>
                    ) : (
                      <>
                        {panel.kind === "project" ? (
                          <ProjectDetail
                            projectId={panel.id}
                            backLabel={detailBackLabel}
                            onBack={closePanel}
                            onOpen={(kind, id) => openPanel({ kind, id }, { preserveParent: true })}
                          />
                        ) : panel.kind === "space" ? (
                          <>
                            <SpacesPage
                              initialSelectedId={panel.id}
                              backLabel={detailBackLabel}
                              panel
                              onClose={closePanel}
                            ></SpacesPage>
                          </>
                        ) : (
                          <>
                            <ChatsPage
                              initialSelectedId={panel.id}
                              panel
                              onClose={closePanel}
                            ></ChatsPage>
                          </>
                        )}
                      </>
                    )}
                  </>
                )}
              </>
            )}
            {panel.kind !== "profile" && panel.kind !== "contact" && panel.kind !== "share" && (
              <ViewControls filterId={`detail-${panel.kind}-${panel.id}`} mapOn={false} restoreOnly />
            )}
          </aside>
        </>
      ) : null}
      {/* Paid plans: the upgrade sheet where a Free account tries to publish, and the launch
          promo's one-time welcome note (docs/specs/subscriptions.md). */}
      <UpgradeHost account={signedIn ? demo.me.id : null} onSeePlans={() => {
        state.settingsGroup = "plan";
        state.menuOpen = true;
      }} />
      <FileLimitHost />
      {guestAccount ? <KeepSafeHost people={demo.people} onSignUp={() => guestAccount("signup", { plus: true })} /> : null}
      {signedIn ? <PlusSignupHost kept={{ people: metPeople(demo.people).length, chats: demo.conversations.filter(({ request }) => !request).length, notes: demo.contacts.filter(({ notes }) => notes?.trim()).length }} /> : null}
      {signedIn && !plusSignup.pending ? <PlusEndedHost onHistory={() => { state.settingsGroup = "backups"; state.menuOpen = true; }} /> : null}
      {state.composingEvent ? (
        <EventComposer onClose={() => (state.composingEvent = false)}
          onSaved={(id) => openPanel({ kind: "event", id })} />
      ) : null}
      {state.adding ? (
        <SpaceComposer onClose={() => (state.adding = false)}
          onSave={async (draft) => { await backend().spaces!.create(draft); }} />
      ) : null}
    </LayoutMotion>
    </ViewChromeContext.Provider>
  );
}
