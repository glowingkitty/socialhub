// Web reference for the native Apple app: screenshots plus computed geometry/styles of the
// rendered web UI at the same sizes the iOS UI tests use. The comparison on Marco's Mac (apple/README.md)
// checks the simulator screenshots against these (apple/scripts/compare-screenshots.mjs).
//
//   node frontend/scripts/apple-reference.mjs [--base http://127.0.0.1:5187/] [--out dir] [--only people,chats]
//
// Needs a running web app (pnpm --dir frontend dev, or the deployed demo with --base). Uses a
// fixed per-visit seed (crypto.randomUUID) so people appear in the same order as in the native
// UI tests (launch argument -SHSeed apple-reference), reduced motion, and the light palette.
import { chromium } from "@playwright/test";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { recordHandsFree } from "./proof-steps/voice-hold.mjs";
import { seedLocationEvents } from "./proof-steps/discovery-location-filter.mjs";
import { generatedPostPhoto } from "./proof-steps/posts-discovery.mjs";
import { openCachedShare } from "./proof-steps/share-incoming.mjs";
import { installSpeechFixture } from "./proof-steps/chat-spoken-progress.mjs";

import { seedLongChat } from "../tests/fixtures/long-chat.mjs";
import { documentFiles, svgFile } from "../tests/fixtures/document-attachments.mjs";

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const index = args.indexOf(`--${name}`);
  return index >= 0 ? args[index + 1] : fallback;
};
const base = option("base", "http://127.0.0.1:5187/");
const out = path.resolve(option("out", "test-results/apple-reference"));
const only = option("only", "")?.split(",").filter(Boolean);
export const SEED = "apple-reference";

// Same names/sizes as apple/SocialHubUITests (iPhone 17 and iPad Air 11-inch in points).
// safeTop/safeBottom: the simulator's safe-area insets. The web is captured in the area a
// browser would get below the status bar, with its own max(10px, inset) bottom gap, so the
// comparison can lay the web image at `safeTop` and line both up.
export const DEVICES = {
  iphone: { width: 402, height: 874, scale: 3, safeTop: 62, safeBottom: 34 },
  "iphone-mini": { width: 375, height: 812, scale: 3, safeTop: 50, safeBottom: 34 },
  "iphone-promax": { width: 440, height: 956, scale: 3, safeTop: 62, safeBottom: 34 },
  // iPadOS 26 on the iPad Air 11-inch simulator: 32pt status bar (measured from the native
  // top bar and mini map, which sit 32pt below the screen top).
  ipad: { width: 820, height: 1180, scale: 2, safeTop: 32, safeBottom: 20 },
  "ipad-landscape": { width: 1180, height: 820, scale: 2, safeTop: 32, safeBottom: 20 },
  mac: { width: 1180, height: 820, scale: 1, safeTop: 0, safeBottom: 0 },
  // iPhone 17 and 17 Pro Max on their side (owner request, 5 Dec 2026): no status bar; the web
  // gets the whole screen and the simulator's insets through env(safe-area-inset-*) (emulated
  // over CDP, viewport-fit=cover). Native names: LandscapeUITests `<device>-light-landscape-<state>`.
  "iphone-landscape": { width: 874, height: 402, scale: 3, safeTop: 0, safeBottom: 0, insets: { left: 62, right: 62, bottom: 21 } },
  "iphone-promax-landscape": { width: 956, height: 440, scale: 3, safeTop: 0, safeBottom: 0, insets: { left: 62, right: 62, bottom: 21 } },
};
const webHeight = (size) => size.height - size.safeTop - Math.max(0, size.safeBottom - (size.width >= 900 ? 14 : 10));

// Each state: how to reach it from a fresh load, and which elements to measure.
const shell = [".header-left .more-toggle", ".header-right .share", ".header-right .my-profile", ".bottom-nav", ".bottom-nav a[aria-current=page]", ".bottom-nav a span", ".add-fab", ".filter-fab", ".view-fab"];
const heading = [".group-heading", ".group-kicker", ".group-title"];
const lena = 'button[aria-label="View Lena\'s profile"]';
// Jonas (spokeandsteel.cc): followed, never met, no mutual connections.
const jonas = 'button[aria-label="View spokeandsteel.cc\'s profile"]';
const profileTab = (name) => `.profile-page [role="tab"][data-tab="${name}"]`;
const profileMap = ".profile-view-controls .map-fab";
const profileGrid = ".profile-view-controls .grid-fab";
const profileEvents = '.profile-page [role="tab"][data-tab="Events"]';
const emptyProfileSteps = [
  { fill: 'role=textbox[name="Search people"]', value: 'Ada' },
  { click: 'role=button[name="Show results"]' },
  { click: '[data-person-id="example-person-1"] .profile-card' },
];
const gridMeasure = [".posts-view-content", ".profile-posts-content", ".post-grid", ".post-grid-tile", ".post-grid-play", ".grid-fab"];
const fadeMeasure = ['[data-scroll-owner="main-content"][data-scroll-edge="top"]', '[data-scroll-owner="main-content"][data-scroll-edge="bottom"]'];
const controlMeasure = [".options-fab", ".filter-fab", ".map-fab", ".grid-fab"];
const balconyMedia = '[data-post-id="demo-post-folded-light"] .media-button';
const gridBalcony = '[data-post-id="demo-post-folded-light"]';
const viewerStage = '.stage[data-component="PostMediaViewer"]';
const viewerMeasure = [".media-viewer", viewerStage, ".viewer-chrome", ".viewer-chrome footer", ".viewer-close"];
const wideCollectionDevices = ["ipad-landscape", "mac"];
const composerDevices = ["iphone", "ipad", "mac"];
const composerMeasure = [".post-composer", ".post-composer textarea", ".composer-tools", ".composer-audience", ".add-fab"];
const composerFocusDraft = { fill: '#main-content .post-composer textarea', value: "A draft that stays" };
const caption = "A colour study from my sketchbook.";
const postMediaUpload = { upload: '#main-content .post-composer input[data-post-attachment]', generatedPost: true, waitFor: ".composer-media-preview" };
const publishPost = { click: '#main-content .post-composer button[type="submit"]', waitFor: '[data-pinned-post][data-post-highlight]' };
// "Your latest post" (5 Dec 2026; tests/flows/latest-own-post.spec.ts): a compact row above the
// feed that opens the post in place (text-only: a sheet with the full card and its comments).
const latestOwnHeading = "[data-latest-own] .group-title";
const latestOwnRowMeasure = [latestOwnHeading, ".latest-own-row", ".latest-own-avatar", ".latest-own-text", ".latest-own-meta"];
const openLatestOwn = { click: "#main-content .latest-own-row", waitFor: "[data-own-post-open] article.post-card" };
const openOwnProfile = { click: ".app-shell .my-profile", waitFor: ".profile-view-controls .grid-fab" };
const showOwnGrid = { click: ".profile-view-controls .grid-fab", waitFor: ".profile-posts-content .post-grid-tile" };
const openDiagnosticsSettings = { click: 'button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible' };
const openReportProblem = { click: '[data-settings-group="report-problem"]' };
const describeProblem = { fill: '.diagnostics textarea', value: "Synthetic call connected without audio." };
const openVoiceChat = { click: 'role=button[name=/^Open conversation with Christopher/]' };
const tapVoiceMic = { click: 'role=button[name="Record a voice message"]', waitFor: 'role=button[name="Pause recording"]' };
const voiceStates = ["voice-tap-hint", "voice-paused", "voice-locked", "chat-voice-processing"];
const voiceComposer = [".voice-strip", ".voice-bars", ".voice-time", ".voice-cancel", ".voice-pause", ".voice-play", ".send"];
async function prepareSharedPost(page) {
  await openCachedShare(page, { url: "https://example.org/workshop.pdf" }, documentFiles[0].buffer.toString("utf8"));
}

const chooseSharedPost = { click: 'role=button[name="New post"s]' };

async function preparePostAudioDraft(page) {
  await page.evaluate(() => {
    const getUserMedia = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.audio) return getUserMedia(constraints);
      const context = new AudioContext();
      const tone = context.createOscillator();
      const destination = context.createMediaStreamDestination();
      tone.connect(destination);
      tone.start();
      return destination.stream;
    };
    window.__socialhubRoughTranscript = async () => ({ text: "Bring the drill to the workshop on Saturday.", language: "en" });
  });
}

const postAudioDraftSteps = [
  { fill: '#main-content .post-composer textarea', value: "Notes from the garden." },
  { click: 'role=button[name="Record audio clip"]', waitFor: 'text=/^0:02/' },
  { click: 'role=button[name="Done"s]', waitFor: 'role=button[name="Remove audio clip"]' },
];
const postAudioDraftReference = { hash: "posts", fresh: true, explicit: true, devices: composerDevices,
  prepare: preparePostAudioDraft, measure: [...composerMeasure, ".composer-audio", ".composer-audio-close", ".latest-own-row"] };

export const STATES = [
  { id: "share-sheet-compact-post", hash: "chats", fresh: true, explicit: true, devices: ["iphone", "ipad", "mac"],
    prepare: prepareSharedPost, steps: [{ ...chooseSharedPost, waitFor: ".share-post-sheet img[alt='Photo preview']" }],
    measure: [".share-post-sheet", ".composer-audience", ".composer-media-preview", ".composer-submit"] },
  { id: "share-sheet-compact-post-free", hash: "chats", query: { "demo-plan": "free" }, fresh: true, explicit: true,
    devices: ["iphone", "ipad", "mac"], prepare: prepareSharedPost,
    steps: [{ ...chooseSharedPost, waitFor: "dialog.upgrade-sheet" }],
    measure: ["dialog.upgrade-sheet", ".bottom-sheet-header h2"] },
  { id: "share-sheet-compact-event", path: "/dev/preview/EventComposer", query: { chrome: "0", variant: "shared" },
    measure: [".item-times", ".item-where", ".item-audience", ".item-composer-actions"] },
  { id: "share-sheet-pdf", path: "/dev/preview/ShareIncomingSheet", query: { chrome: "0", variant: "pdf" },
    measure: [".share-incoming-preview", ".share-incoming-file img", ".share-incoming-choices"] },
  { id: "share-sheet-pdf-multiple", path: "/dev/preview/ShareIncomingSheet", query: { chrome: "0", variant: "pdf" },
    steps: [{ click: '[data-chat-id="c-mara"]' }, { click: '[data-chat-id="c-climb"]' }], measure: [".share-incoming-compose"] },

  { id: "active-tab-chats-root", hash: "chats", query: { panel: "chat:makers" }, fresh: true, explicit: true, devices: ["iphone", "ipad", "mac"],
    steps: [{ click: '.bottom-nav [data-section="chats"]' }],
    measure: ["#main-content", ".chat-item", ".bottom-nav"] },
  { id: "active-tab-posts-top", hash: "posts", fresh: true, explicit: true, devices: ["iphone", "ipad", "mac"],
    steps: [
      { wheel: "#main-content", deltaY: 400 },
      { click: '.bottom-nav [data-section="posts"]' },
    ], measure: ["#main-content", ".post-composer", ".bottom-nav"] },
  { id: "community-review-local", path: "/dev/preview/CommunityReviewSettings", query: { chrome: "0" } },
  { id: "community-review-off", path: "/dev/preview/CommunityReviewSettings", query: { chrome: "0", variant: "off" } },
  { id: "community-review-cloud", path: "/dev/preview/CommunityReviewSettings", query: { chrome: "0", variant: "cloud" } },

  { id: "chat-tab-returned", hash: "chats", fresh: true, explicit: true, devices: ["iphone", "ipad", "ipad-landscape", "mac"],
    steps: [
      { click: 'role=button[name=/^Open conversation with Friday Makers/]', waitFor: '#chat-messages' },
      { fill: '#context-pane [data-composer-input]', value: "I can bring the spare lamp." },
      { wheel: "#chat-messages", deltaY: -380 },
      { click: '.bottom-nav [data-section="posts"]' },
      { click: '.bottom-nav [data-section="chats"]', waitFor: '#chat-messages' },
    ],
    measure: ["#context-pane", "#chat-messages", "#context-pane [data-composer-input]"] },
  { id: "schedule-hold-hint", hash: "chats", fresh: true, explicit: true, devices: composerDevices,
    steps: [openVoiceChat, { fill: "[data-composer-input]", value: "I can bring the spare lamp.", waitFor: ".composer-schedule-hint" }],
    measure: [".composer-schedule-hint", ".composer-action-row", ".send-slot"] },
  { id: "voice-tap-hint", hash: "chats", devices: composerDevices, explicit: true, steps: [openVoiceChat, tapVoiceMic],
    measure: [...voiceComposer, ".mic-hint"] },
  { id: "voice-paused", hash: "chats", devices: composerDevices, explicit: true,
    click: [openVoiceChat.click, tapVoiceMic.click], steps: [{ click: 'role=button[name="Pause recording"]', waitFor: ".voice-play:enabled" }],
    measure: voiceComposer },
  { id: "voice-locked", hash: "chats", devices: composerDevices, explicit: true,
    click: openVoiceChat.click, voiceLock: true,
    measure: voiceComposer },
  { id: "diagnostics-report", hash: "people", devices: composerDevices, explicit: true, fresh: true, measure: [".settings-menu", ".diagnostics"], steps: [openDiagnosticsSettings, openReportProblem] },
  { id: "diagnostics-review", hash: "people", devices: composerDevices, explicit: true, fresh: true, measure: [".settings-menu", ".diagnostics", ".diagnostic-entries"],
    steps: [openDiagnosticsSettings, openReportProblem, describeProblem, { click: 'role=button[name="Review report"]', waitFor: 'role=button[name="Send report"]' }] },
  { id: "diagnostics-received", path: "/dev/preview/Diagnostics", query: { chrome: "0" },
    devices: composerDevices, explicit: true, measure: [".diagnostics"], steps: [
      describeProblem, { click: 'role=button[name="Review report"]' },
      { click: 'role=button[name="Send report"]', waitFor: 'role=status' },
    ] },
  { id: "diagnostics-privacy", hash: "people", devices: composerDevices, explicit: true, fresh: true, measure: [".settings-menu", ".diagnostics"], steps: [
    openDiagnosticsSettings, { click: '[data-settings-group="privacy"]' }, { click: 'role=button[name="Diagnostics"]' },
  ] },
  { id: "post-schedule-date", path: "/dev/preview/MessageSchedule", query: { chrome: "0", variant: "post" }, measure: [".message-schedule", ".message-schedule input"] },
  { id: "post-drafts", path: "/dev/preview/PostDrafts", query: { chrome: "0", variant: "local" }, devices: composerDevices,
    measure: [".post-drafts", ".post-drafts li", ".message-schedule-actions"] },
  { id: "message-schedule-list", path: "/dev/preview/MessageSchedule", query: { chrome: "0" }, measure: [".message-schedule", ".message-schedule-actions"] },
  { id: "message-schedule-date", path: "/dev/preview/MessageSchedule", query: { chrome: "0", variant: "date" }, measure: [".message-schedule", ".message-schedule input"] },
  { id: "contact-discovery-consent-off", path: "/dev/preview/ContactDiscoveryConsent", query: { chrome: "0" },
    devices: composerDevices, explicit: true, measure: [".contact-discovery-toggle", ".contact-discovery-note"] },
  { id: "contact-discovery-consent-on", path: "/dev/preview/ContactDiscoveryConsent", query: { chrome: "0", variant: "enabled" },
    devices: composerDevices, explicit: true, measure: [".contact-discovery-toggle", ".contact-discovery-note"] },
  { id: "contact-discovery-match", path: "/dev/preview/ContactDiscoveryMatch", query: { chrome: "0" },
    devices: composerDevices, explicit: true, measure: [".contact-discovery-match", ".contact-discovery-match .button"] },
  { id: "profile-photo-question", path: "/dev/preview/PhotoConfirmation", query: { chrome: "0" } },
  { id: "profile-photo-owner-not-confirmed", path: "/dev/preview/PhotoConfirmation", query: { chrome: "0", variant: "owner-not-confirmed" } },
  { id: "profile-photo-owner-attested", path: "/dev/preview/PhotoConfirmation", query: { chrome: "0", variant: "owner-attested" } },
  { id: "photo-question-sheet", path: "/dev/preview/PhotoQuestionSheet", query: { chrome: "0" } },
  { id: "posts-connect-card", path: "/dev/preview/pages/PostsPage", query: { chrome: "0", variant: "connectCard" },
    measure: [".connect-accounts-card", ".connect-accounts-card .button"] },
  { id: "crosspost-direct-settings", path: "/dev/preview/BufferSettings", query: { chrome: "0", variant: "direct" },
    devices: composerDevices, explicit: true, measure: [".buffer-account", ".buffer-actions"] },
  { id: "crosspost-direct-audience", path: "/dev/preview/PostComposer", query: { chrome: "0", variant: "crosspostDirect" },
    devices: composerDevices, explicit: true, measure: [".crosspost-picker", ".crosspost-channel"] },
  { id: "buffer-multi-audience", path: "/dev/preview/PostComposer", query: { chrome: "0", variant: "crosspostMultiAccount" },
    devices: composerDevices, explicit: true, measure: [".crosspost-picker", ".crosspost-channel"] },
  { id: "buffer-multi-account", path: "/dev/preview/BufferSettings", query: { chrome: "0", variant: "multiAccount" },
    devices: composerDevices, explicit: true, measure: [".buffer-account", ".buffer-actions", ".buffer-channel"] },
  { id: "congress-schedule", hash: "events", query: { panel: "event:40c3" }, fresh: true,
    devices: composerDevices, steps: [{ fill: ".event-schedule input", value: "onesie" }],
    measure: [".event-schedule", ".event-schedule input", ".event-schedule li button"] },
  { id: "congress-session", hash: "events", query: { panel: "event:40c3" }, fresh: true,
    devices: composerDevices, steps: [{ fill: ".event-schedule input", value: "onesie" }, { click: ".event-schedule li button" }],
    measure: [".detail h1", ".detail .venue", ".conference-back"] },

  { id: "people-combined", hash: "people", fresh: true, devices: composerDevices,
    steps: [{ scroll: '[data-group="in-town"] .group-title' }],
    measure: ['[data-group="in-town"] .group-title', '.people-grid', '.profile-card'] },
  // "Shown around …" (docs/specs/people-location.md; PeopleLocationUITests).
  { id: "people-location", hash: "people", fresh: true, devices: composerDevices,
    click: '[data-testid="people-location-line"]',
    measure: ['[data-testid="people-location-line"]', '[data-testid="people-location-panel"]', '[data-testid="map-area"]'] },
  { id: "people-combined-map", hash: "people", fresh: true, devices: composerDevices, click: ".map-fab",
    measure: [".people-map", ".people-map-legend", "[data-badge=current]"] },
  { id: "people-current-city-hidden", hash: "people", fresh: true, devices: composerDevices,
    click: [".map-fab", 'role=button[name="Current city"]'],
    measure: [".people-map", ".people-map-legend"] },
  { id: "people-bars-top-restored", hash: "people", fresh: true, devices: ["iphone", "ipad"],
    steps: [{ wheel: ".people-grid .profile-card", deltaY: 220, waitFor: ".app-shell[data-chrome-hidden]" },
      { top: ".app-shell", waitFor: ".app-shell:not([data-chrome-hidden])" }],
    measure: [...shell, ".people-grid"] },

  { id: "people-compact", hash: "people", fresh: true, devices: composerDevices,
    steps: [{ scroll: ".people-grid .profile-card" }, { pinch: ".people-grid .profile-card", waitFor: '[data-people-density="compact"]' }],
    measure: [".people-grid", ".profile-card", ".profile-card .identity strong"] },
  { id: "profile-connected-actions", hash: "people", fresh: true, devices: composerDevices,
    steps: [{ click: '[data-person-id="marco"] .profile-card', waitFor: ".profile-header .with-call" }],
    measure: [".profile-header .actions", ".profile-header .primary-action", ".relation-trigger",
      ".profile-sections-bar", ".inline-profile-controls"] },
  ...[["year-only", "yearOnly"], ["month-and-year", "monthAndYear"]].map(([id, variant]) => ({
    id: `contact-meeting-${id}`, path: "/dev/preview/ContactForm", query: { chrome: "0", variant },
    devices: composerDevices, explicit: true, steps: [{ scroll: ".meeting-date-fields" }],
    measure: [".meeting-date-fields", ".home-address"] })),
  { id: "contact-crop", hash: "add_contact", fresh: true, devices: composerDevices,
    steps: [{ click: ".manual-entry button" },
      { upload: 'input[aria-label="Take or choose a photo of you two"]', waitFor: "dialog.contact-image-crop" }],
    measure: ["dialog.contact-image-crop", ".contact-image-crop-actions"] },

  { id: "contact-crop-drawing", hash: "add_contact", fresh: true, devices: composerDevices,
    steps: [{ click: ".manual-entry button" },
      { upload: 'input[aria-label="Take or choose a photo of you two"]', waitFor: "dialog.contact-image-crop" },
      { click: 'role=button[name="Draw"]', waitFor: ".drawing-surface" }],
    measure: ["dialog.contact-image-crop", ".drawing-surface", ".drawing-tools"] },
  { id: "community-listing-source", path: "/dev/preview/CommunityListingSource", query: { chrome: "0" },
    devices: composerDevices, measure: ["[data-component=CommunityListingSource]", "[data-component=CommunityListingSource] a"] },
  { id: "post-author-profile", hash: "posts", fresh: true, devices: composerDevices,
    steps: [{ click: '[data-post-id="drawing"] button.author', waitFor: ".profile-posts-content .post-grid-tile" }],
    measure: [".portrait-wrap", ".header-bg", ".profile-header h1", ".profile-posts-content", ".post-grid-tile"] },
  // Owner (6 Dec 2026): a post's picture opens the profile on its Posts tab (PostAvatarTapUITests).
  { id: "post-avatar-profile-posts", hash: "posts", fresh: true, devices: composerDevices,
    steps: [{ click: '[data-post-id="craft-night"] button.author img.avatar', waitFor: '[role="tab"][aria-selected="true"]' }],
    measure: [".profile-header h1", '[role="tab"][aria-selected="true"]', ".profile-posts-content"] },
  { id: "latest-own-avatar-profile", hash: "posts", fresh: true, devices: composerDevices,
    steps: [{ click: ".latest-own-row .latest-own-author", waitFor: '[role="tab"][aria-selected="true"]' }],
    measure: [".profile-header h1", '[role="tab"][aria-selected="true"]', ".profile-posts-content"] },
  { id: "post-viewer-next", hash: "posts", fresh: true, devices: composerDevices,
    steps: [{ click: '[data-post-id="craft-night"] .media-button', waitFor: viewerStage },
      { click: 'role=button[name="Next media"]' }],
    measure: [...viewerMeasure, ".viewer-previous", ".viewer-next"] },
  { id: "profile-contact-methods", hash: "people", fresh: true, devices: composerDevices,
    steps: [{ click: lena }, { click: profileTab("About me"), waitFor: ".about-messengers" }],
    measure: [".about-messengers", ".messenger-heading", ".profile-page .panel.stack"] },
  { id: "profile-meeting-details", hash: "people", fresh: true, devices: composerDevices,
    steps: [{ click: lena }, { click: 'role=button[name="You met in June 2025 at Neighbourhood Garden"]', waitFor: ".met-here time" }],
    measure: [".met-at", ".met-here", ".met-here time", ".met-here .map-preview"] },
  { id: "fullscreen-profile-picture", path: "/dev/preview/AvatarViewer", query: { chrome: "0" },
    devices: composerDevices, measure: ["dialog.avatar-viewer", "img[data-avatar-image]", ".av-top"] },
  // No AI labels on profile media (owner, 19 Dec 2026): the AI header, card and full-screen
  // states of 5 Dec 2026 are gone on web and Apple.
  // A private picture and background still on their way to this device (Marco, 7 Dec 2026;
  // docs/specs/profile-images.md "Own devices"): the loading fill, never the public ones. Apple:
  // `-SHProfileHeaderPreview <variant>`, ProfileImagesUITests, same names.
  ...["ownPrivateLoading", "connectedPrivateLoading"].map((variant) => ({
    id: `profile-header-${variant}`, path: "/dev/preview/ProfileHeader", query: { chrome: "0", variant }, devices: ["iphone", "ipad"],
    explicit: true, measure: [".portrait-wrap", ".portrait[data-loading]", ".header-bg[data-loading]", ".profile-header h1"] })),
  // Call transcription (docs/specs/voice-transcription.md "D. Calls"): the consent prompt, the
  // glowing toggle while it runs, the stopped note, and the transcript item in the chat. Apple:
  // CallTranscriptionViews.swift (`call-transcribe`, `call-transcribe-prompt`,
  // `call-transcribe-status`, `call-transcript`); UI test CallTranscriptionUITests.
  ...[["asked", "transcribeAsked"], ["active", "transcribeActive"], ["stopped", "transcribeStopped"]].map(([name, variant]) => ({
    id: `call-transcribe-${name}`, path: "/dev/preview/CallScreen", query: { chrome: "0", variant }, devices: ["iphone", "ipad"],
    explicit: true, measure: [".call-controls", ".call-transcribe", ".call-transcribe-prompt", ".call-transcribe-status"] })),
  // "Leave a message" on an unanswered outgoing call (docs/specs/calls.md "Leave a message"):
  // ringing for 5 seconds, declined, a busy video call. Apple: CallViews.swift
  // (`call-leave-message`); UI test CallLeaveMessageUITests.
  ...[["voice", "leaveVoice"], ["declined", "leaveDeclined"], ["video", "leaveVideo"]].map(([name, variant]) => ({
    id: `call-leave-message-${name}`, path: "/dev/preview/CallScreen", query: { chrome: "0", variant }, devices: ["iphone", "ipad"],
    explicit: true, measure: [".call-leave-message", ".call-controls"] })),
  // A call the network kept from connecting (docs/specs/calls.md "When a call can't connect"):
  // the plain reason stays until closed (`call-network-peer` / `-server`); UI test CallNetworkFailureUITests.
  ...[["peer", "networkPeer"], ["server", "networkServer"]].map(([name, variant]) => ({
    id: `call-network-${name}`, path: "/dev/preview/CallScreen", query: { chrome: "0", variant }, devices: ["iphone", "ipad"],
    explicit: true, measure: [".call-controls"] })),
  // Greyed-out toggle tapped (web: note with the app link; Apple: popover, model still downloading).
  { id: "call-transcribe-unavailable", path: "/dev/preview/CallScreen", query: { chrome: "0", variant: "active" }, devices: ["iphone", "ipad"],
    explicit: true, steps: [{ click: ".call-transcribe", waitFor: "#call-transcribe-note" }],
    measure: [".call-controls", ".call-transcribe", "#call-transcribe-note"] },
  // Voice messages in the chat list show their transcript ("🎤 0:07 · …", else "Voice message ·
  // 0:12"; docs/specs/voice-transcription.md "Previews"). Apple: ChatsScreen ChatListItem
  // (accessibility value of `chat-<id>`); UI test TranscriptionUITests.testChatListShowsTheVoiceMessagesTranscript.
  ...[
    ["chat-preview-photo", "ChatListItem", "photoCaption", ".excerpt"],
    ["chat-preview-video", "ChatListItem", "videoOnly", ".excerpt"],
    ["chat-preview-file", "ChatListItem", "fileCaption", ".excerpt"],
    ["chat-preview-deleted", "ChatListItem", "deleted", ".excerpt"],
    ["chat-outgoing-message", "MessageBubble", "outgoing", ".bubble-footer"],
    ["chat-older-message", "MessageBubble", "older", "time"],
    ["chat-older-list", "ChatListItem", "older", "time"],
    ["chat-bubble-deleted", "MessageBubble", "deleted", ".deleted-message"],
    ["chat-unsent-failed", "ChatMessageActions", "failed", ".chat-message-row"],
    ["chat-unsent-sending", "ChatMessageActions", "sending", ".chat-message-row"],
  ].map(([id, component, variant, selector]) => ({
    id, path: `/dev/preview/${component}`, query: { chrome: "0", variant },
    devices: composerDevices, measure: [selector],
  })),
  { id: "chat-first-unread", path: "/dev/preview/pages/ChatsPage", query: { chrome: "0", variant: "unreadPlayback" },
    devices: composerDevices, explicit: true, measure: [".chat-unread-divider", ".messages"] },
  { id: "chat-playing-voice", path: "/dev/preview/pages/ChatsPage", query: { chrome: "0", variant: "unreadPlayback" },
    devices: composerDevices, explicit: true, steps: [{ click: '[data-message-id="first-unread-voice"] .cf-play',
      waitFor: '[data-message-id="second-unread-voice"][data-playback-current]' }], measure: ["[data-playback-current]", ".cf-play"] },
  { id: "chats-voice-preview", path: "/dev/preview/pages/ChatsPage", query: { chrome: "0", variant: "voiceList" }, devices: ["iphone", "ipad"],
    explicit: true, measure: [".chat-item", ".excerpt"] },
  ...[
    ["chat-voice-summary", "ChatFiles", "summary", false],
    ["chat-voice-summary-full", "ChatFiles", "summary", true],
    ["chat-voice-no-summary", "ChatFiles", "long", false],
    ["chat-text-summary", "MessageBubble", "summary", false],
    ["chat-text-summary-full", "MessageBubble", "summary", true],
    ["chat-text-no-summary", "MessageBubble", "fullText", false],
  ].map(([id, component, variant, expanded]) => ({
    id, path: `/dev/preview/${component}`, query: { chrome: "0", variant },
    devices: composerDevices, explicit: true,
    steps: expanded ? [{ click: component === "ChatFiles" ? 'role=button[name="Show transcript"]' : 'role=button[name="Show full message"]', waitFor: 'role=button[name="Show summary"]' }] : [],
    measure: [".message-summary", ".message-summary-toggle", ".cf-transcript", ".bubble"],
  })),
  // A rough transcript from the web's in-browser model, marked (docs/specs/voice-transcription.md "Web").
  { id: "post-spoken-subtitles", path: "/dev/preview/PostMediaViewer", query: { chrome: "0", variant: "video" },
    explicit: true, devices: ["iphone", "ipad"], measure: [".viewer-audio-captions", ".viewer-playback"] },
  { id: "chat-speak-new-messages", hash: "chats", fresh: true, devices: composerDevices, explicit: true,
    click: '.chat-item[aria-label*="Christopher"]', measure: [".chat-unread-divider", ".speak-new-messages button"] },
  { id: "chat-speak-message-menu", path: "/dev/preview/pages/ChatsPage", query: { chrome: "0", variant: "unreadPlayback" },
    devices: composerDevices, explicit: true, steps: [{ press: '[data-message-id="voice-boundary"]', key: "Shift+F10" }],
    measure: [".chat-message-menu", '[data-action="speak"]'] },
  { id: "chat-read-aloud-progress", path: "/dev/preview/pages/ChatsPage", query: { chrome: "0", variant: "unreadPlayback" },
    devices: composerDevices, explicit: true, steps: [async (page) => {
      await installSpeechFixture(page, ["That’s everything for the workshop."]);
      await page.reload();
      await page.locator('[data-message-id="voice-boundary"]').press("Shift+F10");
      await page.getByRole("button", { name: "Speak message", exact: true }).click();
      await page.locator(".speech-progress [data-spoken]").first().waitFor();
    }],
    measure: [".bubble", ".speech-progress [data-spoken]"] },
  { id: "chat-read-aloud-complete", path: "/dev/preview/MessageBubble", query: { chrome: "0", variant: "older" },
    devices: composerDevices, explicit: true, measure: [".bubble", ".bubble p"] },
  // "Transcribed on device:" above a voice message's transcript (Apple `voice-transcript-label`).
  ...["loading", "generating", "failed"].map((phase) => ({
    id: `chat-summary-${phase}`, path: "/dev/preview/ChatFiles", query: { chrome: "0", variant: "long", summaryReference: phase },
    devices: composerDevices, explicit: true,
    steps: [{ waitFor: phase === "loading" ? 'role=progressbar[name="Loading model…"]'
      : phase === "generating" ? 'role=progressbar[name="Summarising…"]' : '.message-summary-note[role="status"]' }],
    measure: [".message-summary-progress", ".message-summary-note", ".cf-transcript"],
  })),
  { id: "chat-voice-processing", path: "/dev/preview/MessageComposer", query: { chrome: "0", variant: "voice" },
    devices: composerDevices, explicit: true,
    prepare: async (page) => {
      await page.getByRole("button", { name: "Record a voice message" }).press("Enter");
      await page.getByRole("timer", { name: "Recording time" }).waitFor();
      // Keep audio preparation pending for the transient state capture.
      await page.evaluate(() => { AudioContext.prototype.decodeAudioData = () => new Promise(() => {}); });
      await page.getByRole("button", { name: "Send", exact: true }).click();
      await page.getByRole("status").filter({ hasText: "Removing pauses…" }).waitFor();
    },
    measure: ['.voice-strip', '.voice-strip [role="status"]'] },
  { id: "chat-voice-shortened", path: "/dev/preview/ChatFiles", query: { chrome: "0", variant: "pausesRemoved" },
    devices: composerDevices, explicit: true, measure: [".cf-voice", ".cf-transcript-label"] },
  { id: "chat-voice-transcript-label", path: "/dev/preview/ChatFiles", query: { chrome: "0", variant: "pauses" },
    devices: composerDevices, explicit: true, measure: [".cf-transcript-label", ".cf-transcript"] },
  { id: "chat-voice-progress", path: "/dev/preview/ChatFiles", query: { chrome: "0" },
    devices: composerDevices, explicit: true, steps: [{ click: ".cf-play", waitFor: "[data-spoken]" }],
    measure: [".cf-transcript", "[data-spoken]"] },
  { id: "chat-voice-complete", path: "/dev/preview/ChatFiles", query: { chrome: "0" },
    devices: composerDevices, explicit: true, steps: [{ click: ".cf-play", waitFor: '.cf-voice:not([data-playing]) [data-spoken]' }],
    measure: [".cf-transcript", "[data-spoken]"] },
  { id: "chat-voice-rough", path: "/dev/preview/ChatFiles", query: { chrome: "0", variant: "rough" }, devices: ["iphone", "ipad"],
    explicit: true, measure: [".cf-transcript", ".cf-rough"] },
  // Calls only between people marked as met (docs/specs/calls.md "Who can call whom"): the dimmed
  // call button, tapped, with its explanation. Apple: `LockedChatCallButton` (CallViews.swift);
  // UI test ChatCallLockedUITests (`call-locked`).
  { id: "call-locked", path: "/dev/preview/ChatCallButton", query: { chrome: "0", variant: "notMetLink" }, devices: ["iphone", "ipad"],
    explicit: true, steps: [{ click: ".chat-call", waitFor: ".chat-call-hint.shown" }],
    measure: [".chat-call", ".chat-call-hint.shown"] },
  // Group calls (docs/specs/calls.md "Group calls"): the grid, video seats, the incoming sheet and
  // the full-video note. Apple: GroupCallViews.swift (`group-call-screen`, `group-call-incoming`);
  // UI test GroupCallsUITests (group-call-active / -video / -incoming).
  ...[["active", "active"], ["video", "video"], ["six", "six"], ["incoming", "incoming"], ["incoming-video-full", "incomingVideoFull"], ["audio-only", "audioOnly"]].map(([name, variant]) => ({
    id: `group-call-${name}`, path: "/dev/preview/GroupCallScreen", query: { chrome: "0", variant }, devices: ["iphone", "ipad"],
    explicit: true, measure: [".group-grid", ".group-tile", ".call-controls", ".group-incoming-who", ".group-incoming-full", ".group-seat-note"] })),
  // One call card per call (Marco, 13 Dec 2026). Apple: `CallCardView` (`call-card-<variant>`);
  // UI test CallTranscriptionUITests.
  ...["summary", "summarising", "preview", "details"].map((variant) => ({
    id: `call-card-${variant}`, path: "/dev/preview/CallCard", query: { chrome: "0", variant }, devices: ["iphone", "ipad"],
    explicit: true, measure: [".call-card", ".call-card-head", ".call-card-summary", ".call-card-summarising", ".call-transcript-lines", ".call-transcript-toggle"] })),
  { id: "call-card-expanded", path: "/dev/preview/CallCard", query: { chrome: "0", variant: "summary" }, devices: ["iphone", "ipad"],
    explicit: true, steps: [{ click: ".call-transcript-toggle" }],
    measure: [".call-card", ".call-transcript-lines", ".call-transcript-avatar", ".call-transcript-download"] },
  { id: "viewer-liked", hash: "posts", fresh: true, devices: composerDevices,

    steps: [{ click: 'role=button[name="Open photo fullscreen"]', waitFor: viewerStage }, { click: 'button.viewer-like[aria-pressed="false"]' }],
    measure: [...viewerMeasure, ".viewer-like"] },
  { id: "post-composer-focused", hash: "posts", fresh: true, steps: [composerFocusDraft], measure: composerMeasure, devices: composerDevices },
  { id: "post-create-sheet", hash: "posts", fresh: true, explicit: true, devices: composerDevices,
    steps: [
      { fill: '#main-content .post-composer textarea', value: 'Workshop plans' },
      { upload: '[data-post-composer] input[data-post-attachment]', postDocument: true, waitFor: '[data-post-composer] img[alt="Photo preview"]' },
      { click: 'role=button[name="Create post"s]', waitFor: '.post-create-sheet [data-post-composer]' },
    ], measure: [".post-create-sheet", ...composerMeasure] },
  { id: "post-composer-collapsed", hash: "posts", fresh: true,
    steps: [composerFocusDraft, { click: "#main-content article.post-card p" }], measure: composerMeasure, devices: composerDevices },
  { id: "post-composer-scrolled", hash: "posts", fresh: true, devices: composerDevices,
    steps: [composerFocusDraft, { scroll: "#main-content article.post-card >> nth=3",
      waitFor: '#main-content .post-composer:not([data-expanded="true"])' }], measure: [...composerMeasure, ".post-card"] },
  { id: "posts-composer", hash: "posts", devices: composerDevices, fresh: true, measure: [...shell, ...composerMeasure] },
  { id: "post-sketch-editor", hash: "posts", devices: composerDevices, fresh: true,
    steps: [{ click: 'role=button[name="Add a sketch"]', waitFor: "dialog.sketch-editor" }],
    measure: ["dialog.sketch-editor", ".drawing-surface", ".drawing-tools"] },
  { id: "post-document-viewer", hash: "posts", devices: composerDevices, fresh: true,
    steps: [
      { click: 'role=button[name="Create post"s]', waitFor: '[data-post-composer] input[data-post-attachment]' },
      { upload: '[data-post-composer] input[data-post-attachment]', postDocument: true, waitFor: '[data-post-composer] img[alt="Photo preview"]' },
      { fill: '[data-post-composer] textarea', value: "Workshop files" },
      { click: '[data-post-composer] button:text-is("Post")', waitFor: '[data-pinned-post] [data-latest-thumb]' },
      { click: '[data-pinned-post] [data-latest-thumb]', waitFor: '.viewer-document' }
    ],
    measure: [...viewerMeasure, ".viewer-document"], },
  { id: "posts-composer-attachment", hash: "posts", devices: composerDevices, fresh: true,
    steps: [postMediaUpload], measure: [...composerMeasure, ".composer-media-preview"] },
  { id: "posts-pinned-grid", hash: "posts", devices: composerDevices, fresh: true, click: ".app-shell > .grid-fab",
    measure: [latestOwnHeading, '[data-latest-own="grid"] .post-grid-tile', ...gridMeasure] },
  { id: "posts-latest-own-row", hash: "posts", devices: composerDevices, fresh: true, measure: latestOwnRowMeasure },
  { id: "posts-latest-own-open", hash: "posts", devices: composerDevices, fresh: true, steps: [openLatestOwn],
    measure: [".post-sheet", "[data-own-post-open] article.post-card", "[data-own-post-open] .comments-reveal"] },
  { id: "own-posts-composer", hash: "posts", devices: composerDevices, fresh: true,
    click: ".app-shell .my-profile", steps: [{ scroll: "#context-pane .post-composer" }],
    measure: [".context-pane", ...composerMeasure, ".profile-posts-content"] },
  { id: "own-post-published", hash: "posts", devices: composerDevices, fresh: true,
    steps: [{ fill: '#main-content textarea', value: "I’ll bring a spare lamp to the repair meetup." },
      publishPost],
    measure: [...composerMeasure, ".latest-own-post", ...latestOwnRowMeasure] },
  { id: "own-profile-post-published", hash: "posts", devices: composerDevices, fresh: true,
    steps: [openOwnProfile, { fill: '#context-pane textarea', value: "Posted from my profile." },
      { click: '#context-pane .post-composer button[type="submit"]', waitFor: '[data-post-highlight]' }],
    measure: [".context-pane", ".profile-post-compose-fab", ".profile-posts-content .post-entry"] },
  { id: "own-post-media-grid", hash: "posts", devices: composerDevices, fresh: true,
    steps: [{ fill: '#main-content textarea', value: caption }, postMediaUpload, publishPost, openOwnProfile, showOwnGrid,
      { scroll: ".profile-posts-content .post-grid-tile" }], measure: gridMeasure },
  { id: "own-post-media-viewer", hash: "posts", devices: composerDevices, fresh: true,
    steps: [{ fill: '#main-content textarea', value: caption }, postMediaUpload, publishPost, openOwnProfile, showOwnGrid,
      { click: ".profile-posts-content .post-grid-tile", waitFor: viewerStage }], measure: viewerMeasure },
  // A link to an own post with its comments (the "Lena commented" demo link is gone, 5 Dec 2026).
  { id: "own-post-comments", path: "/profile/own/posts/my-workbench-update", query: { comments: "1" }, hash: "posts",
    devices: composerDevices, fresh: true,
    measure: [".context-pane", "[data-own-post-target]", ".comments-reveal"] },
  { id: "wide-people-collection", hash: "people", fresh: true, devices: wideCollectionDevices,
    measure: [".section-card-width", ".people-grid", ".people-grid .profile-card"] },
  { id: "wide-posts-collection", hash: "posts", fresh: true, devices: wideCollectionDevices,
    click: ".app-shell > .grid-fab", measure: [".section-card-width", ...gridMeasure] },
  { id: "wide-posts-feed", hash: "posts", fresh: true, devices: wideCollectionDevices,
    measure: [...controlMeasure, ".posts-view-content", ".post-card", ".media-button"] },
  ...["events", "spaces"].map(hash => ({
    id: `wide-${hash}-cards`, hash, fresh: true, devices: wideCollectionDevices,
    measure: [...controlMeasure, ".map.osm", ".section-card-width", ".collection-card-list", ".gathering"],
  })),
  ...["events", "spaces"].map(hash => ({
    id: `live-guest-${hash}`, hash, fresh: true,
    measure: [".section-map-wrap .leaflet-container", ".gathering", ".gathering .thumbnail", ".gathering-map-credit"],
  })),
  ...["events", "spaces", "people", "posts"].map(hash => ({
    id: `wide-${hash}-map`, hash, fresh: true, devices: wideCollectionDevices,
    click: ".app-shell > .map-fab", measure: [".map.osm", ".leaflet-container", ".leaflet-tile", ".map-fab"],
  })),
  { id: "people", hash: "people", measure: [...shell, ...heading, ".people-grid", ".profile-card", ".profile-card .identity strong"] },
  { id: "posts", hash: "posts", measure: [...shell, ...heading, ".post-card", ".post-card .author img", ".post-card .author strong", ".post-card small", ".post-card .post-text", ".post-card .post-location", ".post-card footer", ".post-media"] },
  { id: "posts-search-highlight", hash: "posts", fresh: true, devices: ["iphone", "ipad", "mac"],
    click: ".app-shell > .filter-fab", steps: [
      { fill: 'role=textbox[name="Search posts"]', value: "LÁMP PROTOTYPE" }, { click: 'role=button[name="Show results"]' },
    ], measure: [".post-card", ".post-text mark"] },
  { id: "posts-search-viewer", hash: "posts", fresh: true, devices: ["iphone", "ipad", "mac"],
    click: ".app-shell > .filter-fab", steps: [
      { fill: 'role=textbox[name="Search posts"]', value: "LÁMP PROTOTYPE" }, { click: 'role=button[name="Show results"]' },
      { click: balconyMedia },
    ], measure: [...viewerMeasure, ".viewer-caption-preview mark"] },
  { id: "posts-comments", hash: "posts", fresh: true, click: '#main-content [data-post-id="craft-night"] [data-post-action="comments"]', measure: [".post-card", ".comments-reveal", ".comments h3", ".comments p", ".comments input", ".comments .button"] },
  { id: "posts-actions", hash: "posts", devices: composerDevices, fresh: true, steps: [openLatestOwn],
    measure: ["[data-own-post-open] time", "[data-own-post-open] footer", "[data-own-post-open] footer button"] },
  { id: "posts-share", hash: "posts", devices: composerDevices, fresh: true,
    steps: [openLatestOwn, { click: '[data-own-post-open] [data-post-action="share"]' },
      { click: '.post-share [data-chat-id="christopher"]' }, { click: '.post-share [data-chat-id="makers"]' }],
    measure: [".post-share", ".post-share-link", ".post-share-qr", ".post-share-recipients", ".post-share-send"] },
  { id: "posts-map-times", hash: "posts", devices: composerDevices, fresh: true,
    click: ".app-shell > .filter-fab", steps: [
      { fill: 'role=textbox[name="Search posts"]', value: "labelled the spare tools" },
      { click: 'role=button[name="Show results"]' }, { click: ".app-shell > .map-fab", waitFor: ".latest-post-marker .post-map-time" },
    ], measure: [".people-map", ".latest-post-marker", ".post-map-time"] },
  { id: "posts-map", hash: "posts", fresh: true, click: ".view-fab", measure: [...shell, ".people-map", ".people-map-pin", ".people-map-cluster", ".people-map-count"] },
  { id: "posts-grid", devices: ["iphone", "ipad", "mac"], hash: "posts", fresh: true, click: ".grid-fab", measure: [...shell, ...heading, ...gridMeasure] },
  { id: "posts-map-reopened", devices: ["iphone", "ipad", "mac"], hash: "posts", fresh: true, click: [".grid-fab", ".map-fab", ".map-fab", ".map-fab"], measure: [...shell, ".people-map", ".people-map-canvas", ".leaflet-tile-loaded", ".people-map-marker"] },
  { id: "posts-controls-collapsed", hash: "posts", fresh: true, wheel: { owner: "#main-content", button: ".app-shell > .options-fab" }, measure: [...controlMeasure, ".posts-view-content", ".post-card"] },
  { id: "wide-posts-controls", hash: "posts", devices: ["ipad-landscape", "mac"], measure: [...shell, ...controlMeasure, ".posts-view-content"] },
  { id: "wide-posts-controls-collapsed", hash: "posts", fresh: true, devices: ["ipad-landscape", "mac"],
    wheel: { owner: "#main-content", button: ".app-shell > .options-fab" }, measure: [...shell, ...controlMeasure] },
  { id: "wide-posts-controls-hover", hash: "posts", fresh: true, devices: ["mac"],
    wheel: { owner: "#main-content", button: ".app-shell > .options-fab" }, edgeHover: true, measure: [...shell, ...controlMeasure, ...fadeMeasure] },
  { id: "wide-posts-controls-bottom-hover", hash: "posts", fresh: true, devices: ["mac"],
    wheel: { owner: "#main-content", button: ".app-shell > .options-fab" }, edgeHover: "bottom", measure: [...shell, ...controlMeasure, ...fadeMeasure] },
  { id: "wide-posts-controls-focus", hash: "posts", fresh: true, devices: ["mac"],
    wheel: { owner: "#main-content", button: ".app-shell > .options-fab" }, focusChrome: true, measure: [...shell, ...controlMeasure] },
  { id: "wide-person-controls", hash: "people", fresh: true, devices: ["ipad-landscape", "mac"], click: lena,
    measure: [...shell, ...controlMeasure, ".context-pane"] },
  { id: "post-grid-detail", hash: "posts", fresh: true, click: [".grid-fab", '[data-post-id="demo-post-folded-light"]', 'role=button[name="View post"]'], measure: [".context-pane", ".detail-back", ".post-detail .post-card", ".post-detail .post-media"] },
  { id: "post-image-viewer", hash: "posts", fresh: true, click: balconyMedia, measure: viewerMeasure },
  // Second item of the viewer, so both up/down chevrons (blurred translucent discs) show; the video is paused.
  { id: "post-viewer-chevrons", hash: "posts", fresh: true, click: [balconyMedia, 'role=button[name="Next media"]', 'role=button[name="Pause video"]'],
    measure: [...viewerMeasure, ".viewer-previous", ".viewer-next"] },
  // Like and comment on the right, vertically centred; the arrows 28px clear of them (owner, 29 Nov 2026).
  { id: "post-viewer-actions", hash: "posts", fresh: true, click: [balconyMedia, 'role=button[name="Next media"]', 'role=button[name="Pause video"]'],
    measure: [...viewerMeasure, ".media-actions", ".media-actions button", ".viewer-previous", ".viewer-next", ".viewer-caption", ".viewer-caption-toggle"] },
  // The comments drawer open (bottom sheet on phones, side drawer from 900px); no expand button over it.
  { id: "post-viewer-comments", hash: "posts", fresh: true, click: [balconyMedia, 'role=button[name="Show comments"]'],
    measure: [...viewerMeasure, ".comment-drawer", ".drawer-close", ".media-actions"] },
  { id: "post-image-viewer-focus", hash: "posts", fresh: true, click: [balconyMedia, viewerStage], measure: viewerMeasure },
  { id: "post-image-caption", hash: "posts", fresh: true, click: [balconyMedia, 'role=button[name="Expand caption"]'], measure: [...viewerMeasure, '[aria-label="Full caption"]'] },
  { id: "post-grid-viewer", hash: "posts", fresh: true, click: [".grid-fab", gridBalcony], measure: viewerMeasure },
  { id: "post-video-viewer", hash: "posts", fresh: true, click: ['[data-post-id="demo-post-ink-in-motion"] .media-button', 'role=button[name="Pause video"]'], steps: [
    { click: 'role=slider[name="Video progress"]', fraction: 0.35 },
  ], measure: [...viewerMeasure, 'input[aria-label="Video progress"]'] },
  { id: "events", hash: "events", measure: [...shell, ...heading, ".map-wrap", ".community-pin-label", ".community-cluster", ".gathering", ".gathering .thumbnail", ".gathering .content strong, .gathering .content h3"] },
  { id: "spaces", hash: "spaces", measure: [...shell, ...heading, ".map-wrap", ".gathering", ".gathering .thumbnail"] },
  { id: "events-search-detail", hash: "events", fresh: true, click: ".app-shell > .filter-fab", steps: [
    { fill: 'role=textbox[name="Search events"]', value: "CRAFTING" }, { click: 'role=button[name="Show results"]' },
    { click: 'role=button[name="View Neurodivergent Crafting Night"]' },
  ], measure: [".context-pane h1", ".context-pane mark"] },
  { id: "spaces-search-detail", hash: "spaces", fresh: true, click: ".app-shell > .filter-fab", steps: [
    { fill: 'role=textbox[name="Search spaces"]', value: "COMMON GROUND CAFE" }, { click: 'role=button[name="Show results"]' },
    { click: 'role=button[name="View Common Ground Café"]' },
  ], measure: [".context-pane h1", ".context-pane mark"] },
  { id: "event-detail", hash: "events", click: ".gathering", measure: [".back", ".context-pane", ".hero", ".overview h1", ".attending", ".attending img", ".gathering-action-row", ".gathering-subtitle", ".information > p", ".venue", ".venue .eyebrow", ".venue button", ".information h3", ".people a", ".people img"] },
  { id: "event-detail-controls-hidden", hash: "events", fresh: true, click: 'role=button[name="View Neurodivergent Crafting Night"]', wheel: { owner: "#context-pane", button: ".detail-options-fab" }, measure: [...controlMeasure, ".context-pane .back", ".app-header", ".nav-position"] },
  { id: "space-linked-events", hash: "spaces", query: { panel: "space:xhain" }, fresh: true,
    steps: [{ click: 'role=tab[name="Events"]', waitFor: ".space-linked-events .gathering" }],
    measure: [".space-linked-events", ".space-linked-events .gathering"] },
  { id: "space-removal-request", hash: "spaces", query: { panel: "space:xhain" }, fresh: true,
    steps: [{ click: 'role=button[name="Request removal"]' }],
    measure: [".catalog-removal-dialog", ".removal-reasons", ".removal-field"] },
  { id: "space-about-bottom", hash: "spaces", query: { panel: "space:xhain" }, fresh: true,
    measure: [".information .section-header", ".information .people a", ".catalog-removal-footer", ".catalog-removal-link"] },
  { id: "space-people-met-here", hash: "spaces", query: { panel: "space:xhain" }, fresh: true,
    steps: [{ click: 'role=tab[name="People met here"]', waitFor: ".space-met-list" }],
    measure: [".space-met-here", ".space-met-here .section-header", ".space-met-note", ".space-met-list a", ".space-met-list img"] },
  { id: "space-people-met-here-empty", hash: "spaces", query: { panel: "space:cafe" }, fresh: true,
    steps: [{ click: 'role=tab[name="People met here"]', waitFor: ".space-met-here" }],
    measure: [".space-met-here", ".space-met-note"] },
  { id: "space-events-explainer", hash: "spaces", query: { panel: "space:xhain" }, fresh: true,
    steps: [{ click: 'role=tab[name="Events"]', waitFor: ".space-explainer" }],
    measure: [".space-explainer", ".space-explainer .section-header", ".space-explainer p", ".space-explainer .button"] },
  { id: "space-communities-explainer", path: "/dev/preview/SpaceCommunities", query: { chrome: "0" },
    measure: [".space-explainer", ".space-explainer .section-header", ".space-explainer p", ".space-explainer .button"] },
  { id: "space-share-sheet", hash: "spaces", query: { panel: "space:xhain" }, fresh: true,
    steps: [{ click: '.gathering-action-row >> role=button[name="Share"s]', waitFor: "dialog.share-sheet" }],
    measure: ["dialog.share-sheet", ".share-sheet .section-header", ".share-sheet-link-block .post-share-qr", ".share-sheet-link-block input", ".post-share-recipients"] },
  { id: "space-detail", hash: "spaces", click: ".gathering", measure: [".back", ".context-pane", ".hero", ".overview h1", ".gathering-subtitle", ".visitors", ".visitors img", ".gathering-action-row", ".profile-sections-bar", ".information > p", ".location", ".location .eyebrow", ".location h2", ".information h3", ".people a"] },
  { id: "project-detail", hash: "people", fresh: true, click: [
    'button[aria-label="View Marco\'s profile"]', 'role=tab[name="Projects"]',
    'button[aria-label="View project The repair library"]',
  ], measure: [".project-breadcrumb", ".context-pane", ".project-hero", ".project-header h1", ".project-follow", ".project-description", ".project-space", ".project-members", ".project-related"] },
  // Events and projects (docs/specs/events-projects.md): composer, online nudge, external link,
  // invited audience, RSVP on the event page, project composer and a created project.
  { id: "events-add", hash: "events", fresh: true, click: ".add-fab", measure: ["dialog.item-composer", "dialog.item-composer h2", "dialog.item-composer label", "dialog.item-composer input", "dialog.item-composer .button", "dialog.item-composer .item-composer-close", ".item-times", ".item-where", ".item-audience", ".item-audience-option"] },
  { id: "event-cover-drawing", hash: "events", fresh: true, devices: composerDevices, click: ".add-fab",
    steps: [{ upload: ".item-media-field input[type=file]", generatedPost: true, waitFor: ".item-media-edit" },
      { click: 'role=button[name="Edit photo"]', waitFor: ".drawing-surface" }],
    measure: [".photo-editor", ".drawing-surface", ".drawing-tools"] },
  { id: "space-composer", path: "/dev/preview/SpaceComposer", query: { chrome: "0" }, devices: composerDevices,
    measure: [".space-composer", ".space-location", ".space-interests"] },
  { id: "space-composer-expanded", path: "/dev/preview/SpaceComposer", query: { chrome: "0" }, devices: composerDevices,
    steps: [{ click: 'role=button[name="Show all"]' }], measure: [".space-composer", ".space-interests", ".ip-categories"] },
  { id: "event-composer-location-interests", path: "/dev/preview/EventComposer", query: { chrome: "0", props: JSON.stringify({ preview: { step: 1 } }) },
    devices: composerDevices, measure: [".item-address", ".tag-editor", ".tag-suggestions"] },
  { id: "event-composer-online", hash: "events", fresh: true, click: ".add-fab", steps: [{ fill: 'role=textbox[name="Event name"]', value: "Board games" }, { click: 'role=button[name="Continue"]' }, { click: 'role=radio[name="Online"]' }, { scroll: ".item-nudge" }], measure: ["dialog.item-composer", "dialog.item-composer h2", "dialog.item-composer label", "dialog.item-composer input", "dialog.item-composer .button", "dialog.item-composer .item-composer-close", ".item-nudge", ".item-nudge strong", ".item-nudge p", ".item-nudge .button"] },
  { id: "event-composer-external", hash: "events", fresh: true, click: ".add-fab", steps: [{ fill: 'role=textbox[name="Event name"]', value: "Board games" }, { click: 'role=button[name="Continue"]' }, { click: 'role=checkbox[name="This event is on an external platform"]' }], measure: ["dialog.item-composer", "dialog.item-composer h2", "dialog.item-composer label", "dialog.item-composer input", "dialog.item-composer .button", "dialog.item-composer .item-composer-close", ".item-check", ".item-hint"] },
  { id: "event-composer-similar", hash: "events", fresh: true, click: ".add-fab", steps: [{ fill: 'role=textbox[name="Event name"]', value: "Crafting night" }, { click: 'role=button[name="Continue"]' }, { fill: 'role=searchbox[name="Space"]', value: "xHain" }, { click: 'role=button[name=/xHain Hack/]' }, { click: 'role=button[name="Continue"]' }, { click: 'role=button[name="Create event"]', waitFor: ".item-similar" }], measure: ["dialog.item-composer", ".item-similar", ".item-similar > strong", ".item-similar > small", ".item-similar li > button", ".item-similar img", ".item-similar > .button"] },
  { id: "event-composer-invited", hash: "events", fresh: true, click: ".add-fab", steps: [{ fill: 'role=textbox[name="Event name"]', value: "Board games" }, { click: 'role=button[name="Continue"]' }, { fill: 'role=searchbox[name="Space"]', value: "xHain" }, { click: 'role=button[name=/xHain Hack/]' }, { click: 'role=button[name="Continue"]' }, { click: 'role=radio[name=/^Only people I invite/]' }, { scroll: ".item-invitees" }], measure: ["dialog.item-composer", "dialog.item-composer h2", "dialog.item-composer label", "dialog.item-composer input", "dialog.item-composer .button", "dialog.item-composer .item-composer-close", ".item-invitees", ".item-invitees .item-check"] },
  { id: "event-detail-rsvp", hash: "events", fresh: true, click: 'role=button[name="View Neurodivergent Crafting Night"]', steps: [{ click: 'role=button[name="RSVP"]' }, { click: 'role=button[name="Interested"]' }], measure: [".event-rsvp", ".event-rsvp .join", ".event-rsvp-more .button", ".attending", ".event-actions", ".event-action-row .button"] },
  { id: "event-created-detail", hash: "events", fresh: true, click: ".add-fab", steps: [
    { fill: 'role=textbox[name="Event name"]', value: "Riverside clean-up" },
    { fill: 'role=textbox[name="Description"]', value: "Gloves and bags provided." },
    { click: 'role=button[name="Continue"]' },
    { fill: 'role=searchbox[name="Space"]', value: "xHain" }, { click: 'role=button[name=/xHain Hack/]' },
    { click: 'role=checkbox[name="This event is on an external platform"]' },
    { fill: 'role=textbox[name="Link to the event page"]', value: "https://lu.ma/riverside" },
    { click: 'role=button[name="Continue"]' },
    { click: 'dialog.item-composer button[type="submit"]', wait: 900 },
  ], measure: [".overview h1", ".event-badges", ".item-badge", ".event-rsvp", ".event-links", ".event-external", ".venue", ".event-actions"] },
  { id: "project-composer", hash: "profile", fresh: true, click: '.profile-page [role="tab"][data-tab="Projects"]', steps: [{ click: 'role=button[name="Create project"]' }], measure: ["dialog.item-composer", "dialog.item-composer h2", "dialog.item-composer label", "dialog.item-composer input", "dialog.item-composer .button", "dialog.item-composer .item-composer-close", ".item-links", ".item-audience-option"] },
  { id: "project-created", hash: "profile", fresh: true, click: '.profile-page [role="tab"][data-tab="Projects"]', steps: [
    { click: 'role=button[name="Create project"]' },
    { fill: 'role=textbox[name="Project name"]', value: "Repair café" },
    { fill: 'role=textbox[name="Description"]', value: "Fixing things together every month." },
    { click: 'role=button[name="Continue"]' },
    { click: 'role=button[name="Add a link"]' },
    { fill: 'role=textbox[name="Link 1"]', value: "https://example.org/repair" },
    { click: 'role=button[name="Continue"]' },
    { click: 'dialog.item-composer button[type="submit"]', wait: 900 },
  ], measure: [".project-card", ".project-card-blank", ".project-card strong", ".project-card small"] },
  { id: "events-map", hash: "events", fresh: true, click: ".view-fab", measure: [...shell, ".map-wrap", ".community-pin-label", ".community-cluster", ".leaflet-control-zoom", ".leaflet-control-attribution"] },
  { id: "chats", hash: "chats", measure: [...shell, ".list-heading", ".older-heading", ".chat-item", ".chat-item .portrait", ".chat-item strong", ".chat-item time", ".chat-item .excerpt", ".chat-item .unread"] },
  // One list of all chats; the filter picks Close friends: count badge on the filter button and
  // "Filtered: Close friends · Clear" above the list (ChatsUITests `chats-filtered`).
  { id: "chats-filtered", hash: "chats", fresh: true, click: ".app-shell > .filter-fab", steps: [
    { click: 'role=tab[name="Close friends"]' }, { click: 'role=button[name="Show results"]' },
  ], measure: [...shell, ".filter-fab .filter-count", ".filtered-hint", ".filtered-hint button", ".list-heading", ".chat-item"] },
  // Reply reminders (28 Nov 2026): the Unanswered filter on, waiting chats marked with a bar and
  // a reply arrow (ChatRemindersUITests `chats-unanswered`).
  { id: "chats-unanswered", hash: "chats", fresh: true, click: ".app-shell > .filter-fab", steps: [
    { click: 'role=button[name="Unanswered"]' }, { click: 'role=button[name="Show results"]' },
  ], measure: [...shell, ".filtered-hint", ".chat-item.unanswered", ".row-flag.waiting"] },
  { id: "community-channels-collapsed", path: "/dev/preview/CommunityChatRow", query: { chrome: "0" }, measure: [".community-chat-row > button"] },
  { id: "community-channels-expanded", path: "/dev/preview/CommunityChatRow", query: { chrome: "0", variant: "expanded" }, measure: [".community-chat-row > button", ".community-chat-channels", ".chat-item"] },
  // Group chats (docs/specs/group-chats.md; GroupChatsUITests): "New group" (the name first, then
  // "Invite people" with the 4 most recent chats and two chosen; owner, 5 Dec 2026), the Friday
  // Makers group chat, and its group info.
  { id: "event-map-location-list", hash: "events", fresh: true, explicit: true, prepare: seedLocationEvents,
    steps: [{ click: 'role=button[name="Show map"]' }, { click: 'role=button[name="2 events"]', waitFor: ".map-location-filter" }],
    measure: [".map-location-filter", ".gathering", ".gathering .image-wrap"] },
  { id: "community-create-search", path: "/dev/preview/CommunityCreateSheet", query: { chrome: "0", variant: "long" },
    steps: [{ fill: 'role=searchbox[name="Search Spaces"]', value: "Repair Studio 30" },
      { click: 'role=button[name="Repair Studio 30"]' }], measure: [".community-space-results", ".bottom-sheet-header"] },
  { id: "community-create", path: "/dev/preview/CommunityCreateSheet", query: { chrome: "0" },
    measure: ["dialog.community-create-sheet", ".community-create-sheet input", ".community-create-sheet textarea"] },
  { id: "community-create-from-space", path: "/dev/preview/CommunityCreateSheet", query: { chrome: "0", variant: "fromSpace" },
    measure: ["dialog.community-create-sheet", ".community-create-sheet input[type=checkbox]"] },
  { id: "chat-new-group", hash: "chats", fresh: true, click: 'role=button[name="Start a new chat"]', steps: [
    { click: 'role=button[name=/New group/]' },
  ], measure: ["dialog.new-group-dialog", ".ng-details input", ".ng-photo", ".ng-actions .button"] },
  { id: "chat-new-group-invite", hash: "chats", fresh: true, click: 'role=button[name="Start a new chat"]', steps: [
    { click: 'role=button[name=/New group/]' }, { fill: 'role=textbox[name="Group name"]', value: "Supper club" },
    { click: 'role=button[name="Next"]' }, { click: '.group-people button >> nth=0' }, { click: '.group-people button >> nth=1' },
  ], measure: ["dialog.new-group-dialog", ".group-people button", ".group-count", ".ng-actions .button"] },
  // "Invite people" at the top of a group chat and a join request with Accept / Decline.
  { id: "group-chat-invite", path: "/dev/preview/GroupChatTop", query: { chrome: "0" }, measure: [".gct-invite", ".gct-icon"] },
  { id: "group-join-request", path: "/dev/preview/GroupChatTop", query: { chrome: "0", variant: "requests" },
    measure: [".gct-invite", ".gct-request", ".gct-actions .button"] },
  { id: "chat-group", hash: "chats", click: '.chat-item[aria-label*="Friday Makers"]', measure: [".conversation .chat-header", ".message-row", ".system-line"] },
  { id: "chat-group-presentation", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Friday Makers"]',
    measure: [".chat-pinned-message", ".message-author-avatar", '[data-message-id="makers-table"] time', ".chat-reactions"] },
  { id: "chat-link-preview", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Friday Makers"]',
    steps: [{ fill: 'role=textbox[name="Message"]', value: "https://example.com/repair-guide" }],
    measure: [".chat-link-card", ".chat-link-draft", ".composer-wrap"] },
  // Space and event mentions (docs/specs/chat-mentions.md; ChatMentionsUITests): "@" opens the
  // picker above the composer; a received mention renders inline plus a card.
  { id: "chat-mention-picker", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Christopher"]',
    steps: [{ fill: 'role=textbox[name="Message"]', value: "Want to come to @" }, { click: 'role=textbox[name="Message"]', waitFor: ".mention-picker" }],
    measure: [".mention-picker", ".mention-option", ".mention-badge", ".composer-wrap"] },
  { id: "chat-mention-received", path: "/dev/preview/MessageBubble", query: { chrome: "0", variant: "mentions" },
    measure: [".mention-inline", ".mention-card", ".bubble"] },
  // Shared posts (docs/specs/chat-shared-items.md; ChatSharedItemsUITests): a post card in the
  // bubble, and the neutral card for a post the reader may not see.
  { id: "chat-shared-post", path: "/dev/preview/MessageBubble", query: { chrome: "0", variant: "sharedPost" },
    measure: [".shared-post-card", ".shared-post-avatar", ".shared-post-media", ".bubble"] },
  { id: "chat-shared-post-unavailable", path: "/dev/preview/MessageBubble", query: { chrome: "0", variant: "sharedPostUnavailable" },
    measure: [".shared-post-card", ".bubble"] },
  { id: "chat-group-jump-latest", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Friday Makers"]',
    steps: [{ click: '.chat-pinned-message', waitFor: ".chat-jump-latest" }],
    measure: [".chat-pinned-message", ".chat-jump-latest", ".messages"] },
  { id: "group-info", hash: "chats", click: ['.chat-item[aria-label*="Friday Makers"]', 'role=link[name="Group info for Friday Makers"]'], measure: ["dialog.group-info-dialog", ".gi-photo", ".gi-member", ".gi-option"] },
  // Profiles from a group (docs/specs/group-chats.md "Profiles from a group"; GroupProfilesUITests):
  // a member's name opens their profile with Block and Report; the demo's guest Anna (accepted
  // from a new group's link) has the guest card with "Guest".
  { id: "group-member-profile", hash: "chats", fresh: true,
    click: ['.chat-item[aria-label*="Friday Makers"]', 'role=button[name=/^Open christopher’s profile$/i] >> nth=0'],
    steps: [{ click: profileTab("About me") }, { scroll: ".profile-safety" }],
    measure: [".profile-header h1", ".profile-safety", ".profile-safety .text-button"] },
  { id: "group-guest-profile", hash: "chats", fresh: true, click: 'role=button[name="Start a new chat"]', steps: [
    { click: 'role=button[name=/New group/]' }, { fill: 'role=textbox[name="Group name"]', value: "Board games" },
    { click: 'role=button[name="Next"]' }, { click: 'role=button[name="Skip"]' },
    { click: 'role=log[name="Messages"] >> role=button[name=/Invite people/]' },
    { click: 'role=button[name="Close invite people"]', waitFor: 'role=button[name="Accept Anna"]' },
    { click: 'role=button[name="Accept Anna"]', waitFor: 'role=button[name="Open Anna’s profile"]' },
    { click: 'role=button[name="Open Anna’s profile"]', waitFor: "[data-guest-card]" },
  ], measure: [".profile-header h1", "[data-profile-tag]", "[data-guest-card]", ".profile-safety"] },
  { id: "contact-invite-messengers", path: "/dev/preview/ProfilePage", query: { chrome: "0", variant: "contactInvite" },
    measure: ["dialog.invite-sheet", ".invite-channel"] },
  { id: "contact-invite-consent", path: "/dev/preview/InvitePrompt", query: { chrome: "0" },
    measure: ["dialog.invite-sheet", ".invite-avatar", "dialog.invite-sheet .button"] },
  { id: "contact-invite-connected", path: "/dev/preview/InvitePrompt", query: { chrome: "0", variant: "connected" },
    measure: ["dialog.invite-sheet", ".invite-avatar", "dialog.invite-sheet .button"] },
  { id: "invite-sheet-signed-out", path: "/dev/preview/InvitePrompt", query: { chrome: "0", variant: "signup" },
    measure: ["dialog.invite-sheet", ".invite-avatar", "dialog.invite-sheet .button"] },
  // Group invite links (docs/specs/group-invite-links.md; GroupInviteLinksUITests): "Invite via
  // link" in group info (link, QR, choices) and turned off; the join sheet over the blurred chat
  // for a guest (name and terms), signed in, waiting, and an expired link.
  { id: "group-invite-link", hash: "chats", fresh: true,
    click: ['.chat-item[aria-label*="Friday Makers"]', 'role=link[name="Group info for Friday Makers"]', 'role=button[name=/Invite via link/]'],
    measure: [".gl", ".gl-qr", ".gl-url", ".gl-actions .button", ".gl-settings select", ".gl-privacy"] },
  { id: "group-invite-link-off", path: "/dev/preview/GroupInfo", query: { chrome: "0", variant: "linkOff" }, measure: [".gl", ".gl .button"] },
  { id: "group-join-guest", path: "/dev/preview/GroupJoinPanel", query: { chrome: "0" },
    measure: [".gj-head", ".gj-photo", ".local-profile-field", ".local-profile-consent", ".local-profile-actions .button"] },
  { id: "group-join-signed-in", path: "/dev/preview/GroupJoinPanel", query: { chrome: "0", variant: "signedIn" },
    measure: [".gj-head", ".gj-photo", ".local-profile-actions .button"] },
  { id: "group-join-waiting", path: "/dev/preview/GroupJoinPanel", query: { chrome: "0", variant: "waiting" },
    measure: [".gj-head", ".gj-waiting", ".local-profile-actions .button"] },
  { id: "group-join-waiting-room", path: "/dev/preview/GroupJoinPanel", query: { chrome: "0", variant: "waitingRoom" },
    measure: [".gj-head", ".gj-waiting", ".local-profile-actions .button"] },
  { id: "group-join-full", path: "/dev/preview/GroupJoinPanel", query: { chrome: "0", variant: "full" },
    measure: [".gj-head", ".local-profile-error", ".local-profile-actions .button"] },
  { id: "group-join-expired", path: "/dev/preview/GroupJoinPanel", query: { chrome: "0", variant: "expired" },
    measure: [".gj-problem", ".local-profile-actions .button"] },
  { id: "group-join-sheet", path: "/g/Kq3v8TzR1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1Oo3PrX", hash: "k=Zt5Gh8Jk2Lm4Nb6Vc1Xz3Qw7Er9Ty0Ui5Op8As2DfYZ", fresh: true,
    measure: ["dialog.group-join-sheet", ".gj-backdrop", ".gj-photo", ".local-profile-actions .button"] },
  { id: "chat-profile-header", hash: "chats", click: '.chat-item[aria-label*="Christopher"]', measure: [".chat-header", ".chat-header .partner", ".chat-header .chat-call"] },
  { id: "chat-header-profile", hash: "chats", click: ['.chat-item[aria-label*="Christopher"]', ".chat-header .partner img"], measure: [".profile-page", ".met-at-line"] },
  { id: "long-chat-bottom", hash: "chats", fresh: true, explicit: true, devices: composerDevices,
    prepare: async page => {
      await seedLongChat(page, false, base.replace(/\/$/, ""), async tab => {
        await tab.evaluate(() => sessionStorage.setItem("apple-reference-keep-storage", "1"));
      });
      await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
      await page.locator('[data-message-id="long-9999"]').waitFor({ state: "visible" });
    },
    measure: ['[role="log"]', '[data-message-id="long-9999"]'] },
  { id: "long-chat-unread", hash: "chats", fresh: true, explicit: true, devices: composerDevices,
    prepare: async page => {
      await seedLongChat(page, false, base.replace(/\/$/, ""), async tab => {
        await tab.evaluate(() => sessionStorage.setItem("apple-reference-keep-storage", "1"));
      }, 225);
      await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
      await page.getByRole("log", { name: "Messages" }).locator(".chat-unread-divider").waitFor();
    },
    measure: ['[role="log"]', ".chat-unread-divider", '[data-message-id="long-225"]'] },
  { id: "chat-open", hash: "chats", click: ".chat-item", measure: [".conversation header, .conversation .chat-header", ".conversation [class*=breadcrumb], .conversation .back-chat", ".message-bubble, [data-component=MessageBubble]", "[data-component=MessageComposer]"] },
  { id: "chat-message-actions", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Christopher"]',
    steps: [{ press: '[data-message-id="m3"]', key: "Shift+F10" }],
    measure: [".chat-message-menu", ".chat-quick-reactions", ".chat-message-row[data-menu-open] .bubble", ".chat-menu-actions", ".chat-action-backdrop", ".chat-menu-actions [data-action-icon]"] },
  { id: "sketch-multiple-strokes", hash: "chats", fresh: true, devices: composerDevices,
    steps: [openVoiceChat,
      { click: 'role=button[name="Add a sketch"]', waitFor: ".drawing-surface" },
      ...[[.23, .22], [.45, .46], [.73, .72]].map(([from, to]) => ({
        draw: ".drawing-paper", from: [.15, from], to: [.82, to],
      }))],
    measure: [".drawing-surface", ".drawing-tools"] },
  { id: "sketch-zoom-pen-width", hash: "chats", fresh: true, devices: composerDevices,
    steps: [openVoiceChat,
      { click: 'role=button[name="Add a sketch"]', waitFor: ".drawing-surface" },
      { click: 'role=button[name="Thick pen"]' },
      { draw: ".drawing-paper", from: [.25, .35], to: [.75, .6] },
      ...Array.from({ length: 5 }, () => ({ press: ".drawing-surface", key: "+", waitFor: ".drawing-fit" }))],
    measure: [".drawing-surface", ".drawing-paper", ".drawing-fit", ".drawing-zoom-level", ".drawing-widths"] },
  { id: "sketch-zoom-reset", hash: "chats", fresh: true, devices: composerDevices,
    steps: [openVoiceChat,
      { click: 'role=button[name="Add a sketch"]', waitFor: ".drawing-surface" },
      { click: 'role=button[name="Thick pen"]' },
      { draw: ".drawing-paper", from: [.25, .35], to: [.75, .6] },
      { press: ".drawing-surface", key: "+", waitFor: ".drawing-fit" },
      { click: '.drawing-zoom-level[data-visible="true"]' }],
    measure: [".drawing-surface", ".drawing-paper", ".drawing-zoom-level", ".drawing-widths"] },
  { id: "chat-sketch-editor", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Christopher"]',
    steps: [{ click: 'role=button[name="Add a sketch"]', waitFor: "dialog.sketch-editor" }],
    measure: ["dialog.sketch-editor", ".drawing-surface", ".drawing-tools"] },
  ...[
    ["chat-document-card"],
    ["chat-document-pdf-page-one", "Workshop plan.pdf", "canvas"],
    ["chat-document-pdf-page-two", "Workshop plan.pdf", "canvas", "Next page"],
    ["chat-document-pdf-zoom", "Workshop plan.pdf", "canvas"],
    ["chat-document-word", "Workshop agenda.docx", ".cmv-pdf-page img"],
    ["chat-document-sheet", "Workshop supplies.xlsx", ".cmv-pdf-page img"],
    ["chat-document-svg", undefined, '.viewer-media img[alt*="Workshop sign"]'],
  ].map(([id, name, ready, button]) => ({
    id, hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Christopher"]',
    steps: [
      { upload: 'input[aria-label="Choose an attachment"]', documents: true, waitFor: 'dialog.chat-media-composer' },
      { click: 'dialog.chat-media-composer button:text-is("Send")', waitFor: ".cf-document-thumb" },
      ...(name ? [{ click: `button[aria-label^="Open ${name}"]`, waitFor: ready }] : []),
      ...(button ? [{ click: `role=button[name="${button}"]`, waitFor: 'canvas[aria-label$="page 2"]' }] : []),
      ...(id === "chat-document-pdf-zoom" ? [{ doubleClick: ".cmv-pdf-raster canvas", waitFor: '.cmv-pdf-scroll[data-zoomed="true"]' }] : []),
      ...(id === "chat-document-svg" ? [{ click: ".cm-grid .cm-tile", waitFor: ready }] : []),
    ],
    measure: [".cf-file", ".cf-document-thumb", ...viewerMeasure, ".cmv-pdf", ".cmv-pdf-controls"],
  })),
  { id: "chat-video-inline", hash: "chats", devices: composerDevices, fresh: true,
    steps: [
      { click: 'role=button[name=/^Open conversation with Christopher/]', waitFor: 'role=log[name="Messages"]' },
      { upload: 'input[aria-label="Choose an attachment"]', chatVideo: true, waitFor: 'dialog.chat-media-composer' },
      { fill: 'role=textbox[name="Caption"]', value: "A short video from the walk." },
      { click: 'dialog.chat-media-composer button:text-is("Send")', waitFor: ".cm-inline-video video.playing" },
    ],
    measure: [".cm-grid .cm-tile", ".cm-inline-video video", ".cm-duration"] },
  { id: "chat-video-loop", hash: "chats", devices: composerDevices, fresh: true,
    steps: [
      { click: 'role=button[name=/^Open conversation with Christopher/]', waitFor: 'role=log[name="Messages"]' },
      { upload: 'input[aria-label="Choose an attachment"]', chatVideo: true, waitFor: 'dialog.chat-media-composer' },
      { fill: 'role=textbox[name="Caption"]', value: "A short video from the walk." },
      { click: 'dialog.chat-media-composer button:text-is("Send")', waitFor: ".cm-tile[data-state=ready]" },
      { click: 'role=button[name=/^Open video/]', waitFor: '.chat-media-viewer video[data-ready]' },
    ],
    measure: [".chat-media-viewer", ".viewer-media video", ".viewer-playback", ".viewer-playback .sound"] },
  { id: "chat-media-composer", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Christopher"]',
    steps: [
      { upload: 'input[aria-label="Choose an attachment"]', generatedPost: true, waitFor: "dialog.chat-media-composer" },
      { fill: 'role=textbox[name="Caption"]', value: "A colour study from my sketchbook." },
    ],
    measure: ["dialog.chat-media-composer", ".chat-media-stage", ".chat-media-tools", ".chat-media-strip", ".chat-media-composer footer"] },
  { id: "chat-media-timer", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Christopher"]',
    steps: [
      { upload: 'input[aria-label="Choose an attachment"]', generatedPost: true, waitFor: "dialog.chat-media-composer" },
      { click: 'role=button[name="Media timer"]' },
    ],
    measure: [".chat-media-composer", ".chat-media-options", ".chat-media-tools"] },
  { id: "chat-media-drawing", hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Christopher"]',
    steps: [
      { upload: 'input[aria-label="Choose an attachment"]', generatedPost: true, waitFor: "dialog.chat-media-composer" },
      { click: 'role=button[name="Draw"]' },
    ],
    measure: [".photo-editor", ".drawing-surface", ".drawing-tools"] },
  ...[
    ["chat-reply-draft", "Reply", [".chat-reply-draft", ".chat-quote", ".composer-wrap"]],
    ["chat-message-pin", "Pin", [".chat-pinned-message", ".chat-header", ".messages"]],
    ["chat-forward-picker", "Forward", [".chat-message-dialog", ".chat-forward-destinations"]],
    ["chat-select-text", "Select text", [".chat-message-row[data-selecting-text]", "[data-message-selectable]"]],
    ["chat-message-selection", "Select messages", [".chat-message-toolbar", ".chat-message-row[data-checked]"]],
  ].map(([id, action, measure]) => ({
    id, hash: "chats", devices: composerDevices, fresh: true,
    click: '.chat-item[aria-label*="Christopher"]',
    steps: [{ press: '.chat-message-row[tabindex="0"]', key: "Shift+F10" },
      { click: `role=button[name="${action}"]` }], measure,
  })),
  { id: "chat-voice-select-text", path: "/dev/preview/pages/ChatsPage", query: { chrome: "0", variant: "voiceList" },
    devices: composerDevices, fresh: true, explicit: true, click: '.chat-item[aria-label*="Christopher"]',
    steps: [{ press: '[data-message-id="voice-list-christopher"]', key: "Shift+F10" },
      { click: 'role=button[name="Select text"s]' }], measure: ["[data-selecting-text]", ".cf-transcript"] },
  { id: "chat-clear-confirmation", hash: "chats", devices: composerDevices, fresh: true,
    click: ['.chat-item[aria-label*="Christopher"]', 'role=button[name="Chat info"]'],
    steps: [{ click: 'role=button[name="Clear chat"]' }],
    measure: [".chat-message-dialog", ".chat-message-dialog button"] },
  // Chat info (owner, 5 Dec 2026): "…" opens it full screen; Apple ChatInfoView.
  { id: "chat-info", hash: "chats", fresh: true,
    click: ['.chat-item[aria-label*="Christopher"]', 'role=button[name="Chat info"]'],
    measure: [".chat-info", ".ci-person img", ".ci-action", ".ci-tabs button", ".ci-empty"] },
  { id: "chat-info-block-confirm", hash: "chats", fresh: true,
    click: ['.chat-item[aria-label*="Lena"]', 'role=button[name="Chat info"]', 'role=button[name="Block Lena"]'],
    measure: [".confirm-sheet", ".confirm-sheet button"] },
  { id: "chat-blocked", hash: "chats", fresh: true,
    click: ['.chat-item[aria-label*="Lena"]', 'role=button[name="Chat info"]', 'role=button[name="Block Lena"]'],
    steps: [{ click: '.confirm-sheet >> role=button[name="Block"s]' },
      { click: 'role=button[name="Back to the chat with Lena"]' }],
    measure: [".chat-blocked", ".chat-blocked button"] },
  // Disappearing messages (owner, 6 Dec 2026): Apple DisappearingPickerView and the top line.
  { id: "chat-disappearing-picker", hash: "chats", fresh: true,
    click: ['.chat-item[aria-label*="Christopher"]', 'role=button[name="Chat info"]', '[data-testid="chat-disappearing"]'],
    measure: [".disappearing-picker", ".dp-options button", ".dp-note"] },
  { id: "chat-disappearing-on", hash: "chats", fresh: true,
    click: ['.chat-item[aria-label*="Christopher"]', '[data-testid="disappearing-top"]'],
    steps: [{ click: '.dp-options >> role=radio[name="1 hour"]' }],
    measure: [".disappearing-top", ".system-line", ".bubble-timer"] },
  // Profile Share (owner, 5 Dec 2026): Apple ProfileShareSheet.
  { id: "profile-share", hash: "chats", fresh: true,
    click: ['.chat-item[aria-label*="Lena"]', ".chat-header .partner", 'role=button[name="Share"s]'],
    measure: [".profile-share", ".post-share-qr", ".post-share-link"] },
  { id: "chat-emoji", hash: "chats", click: [".chat-item", "[data-component=MessageComposer] .emoji"], measure: [".emoji-panel", ".emoji-search", ".categories .category", ".panel-heading", ".emoji-cell", ".panel-tabs", ".panel-tab"] },
  // Chat swipe actions, released partway so the row snaps open (lena: Archive/Delete/Mute
  // on the left, Unread/Pin/Remind on the right).
  { id: "chat-swipe-left", hash: "chats", fresh: true, drag: { target: '.chat-swipe-row[data-chat-id="lena"]', dx: -120 }, measure: [".chat-swipe-row", ".swipe-actions.end .swipe-action", ".swipe-action span", ".swipe-content"] },
  { id: "chat-swipe-right", hash: "chats", fresh: true, drag: { target: '.chat-swipe-row[data-chat-id="lena"]', dx: 120 }, measure: [".chat-swipe-row", ".swipe-actions.start .swipe-action", ".swipe-action span", ".swipe-content"] },
  { id: "profile", hash: "profile", measure: [".back", ".header-circle", ".portrait-wrap", ".profile-header h1", ".lives-in", ".description", ".main-action", ".tabs", ".tabs button"] },
  { id: "profile-section-switched", hash: "profile", fresh: true, devices: ["iphone", "ipad"],
    steps: [{ click: '.profile-sections-track button >> nth=1' }],
    measure: [".profile-sections-bar", '[role="tab"][aria-selected="true"]', ".profile-section-pane:not([inert])"] },
  { id: "profile-section-scrubbed", hash: "profile", fresh: true, devices: ["iphone", "ipad"],
    steps: [{ click: '.profile-sections-track button >> nth=2' }],
    measure: [".profile-sections-bar", '[role="tab"][aria-selected="true"]', ".profile-section-pane:not([inert])"] },
  { id: "person", hash: "people", click: ".profile-card >> nth=1", measure: [".back", ".header-circle", ".portrait-wrap", ".profile-header h1", ".lives-in", ".met-at", ".description", ".actions", ".side-action", ".primary-action", ".tabs", ".tabs button", ...gridMeasure] },
  { id: "person-posts-empty", hash: "people", fresh: true, devices: ["iphone", "ipad"],
    click: ".app-shell > .filter-fab", steps: emptyProfileSteps,
    measure: [".profile-posts-content .empty", ".context-pane .filter-fab"] },
  { id: "person-events-empty", hash: "people", fresh: true, devices: ["iphone", "ipad"],
    click: ".app-shell > .filter-fab", steps: [...emptyProfileSteps, { click: profileEvents }],
    measure: [".context-pane .section-body .empty", ".context-pane .filter-fab"] },
  // Widening circles (web c916744): Follow only when not met, the mutual tab only with real
  // mutuals, the private messengers card, bars back after 2.5 s (WideningCirclesUITests).
  { id: "person-met-actions", hash: "people", fresh: true, click: lena, measure: [".actions", ".side-action", ".primary-action", ".tabs button"] },
  { id: "person-not-met-follow", hash: "people", fresh: true, click: jonas, measure: [".actions", ".side-action", ".primary-action", ".tabs button"] },
  { id: "person-mutual-tab", hash: "people", fresh: true, click: [lena, profileTab("We both have met")],
    measure: [".tabs button", ".mutual-grid", ".mutual-grid .profile-card"] },
  { id: "person-private-messengers", hash: "people", fresh: true, click: [lena, profileTab("About me")],
    steps: [{ scroll: ".about-messengers" }], measure: [".about-messengers", ".messenger-circle", ".add-circle", ".edit-toggle", ".private-form"] },
  // About me as messenger circles (shared ones without a lock) and simple rows (28 Nov 2026);
  // native ConnectFlowUITests.testConnectFlowScreenshots: person-about-messengers.
  { id: "person-about-messengers", hash: "people", fresh: true, click: [lena, profileTab("About me")],
    steps: [{ scroll: ".about-messengers" }],
    measure: [".about-messengers", ".messenger-circles li", ".messenger-circle", ".add-circle", ".lock-badge", ".about-rows", ".about-rows li", ".about-rows .row-label"] },
  // Own About me with one audience switch (owner correction, 5 Dec 2026): the version for people
  // you've met, the one for everyone, and the ways to reach you with none yet; native
  // OwnAboutUITests: own-about-met, own-about-everyone, own-about-messengers-empty.
  { id: "own-about-met", hash: "people", fresh: true, click: [openOwnProfile.click, profileTab("About me")],
    steps: [{ scroll: ".own-about-audience" }], measure: [".audience-switch", ".audience-switch button", ".own-about-note", ".own-about-group"] },
  { id: "own-about-everyone", hash: "people", fresh: true,
    click: [openOwnProfile.click, profileTab("About me"), '[data-testid="about-audience-public"]'],
    steps: [{ scroll: ".own-about-audience" }], measure: [".audience-switch", ".audience-switch button", ".own-about-note", ".own-about-group"] },
  { id: "own-about-messengers-empty", hash: "people", fresh: true, click: [openOwnProfile.click, profileTab("About me")],
    steps: [{ scroll: ".own-messengers" }], measure: [".own-messengers", ".add-circle", ".row-hint"] },
  // About me story (owner request, 5 Dec 2026): the editor in your own About me, the prompt
  // form; native AboutStoryUITests: own-story-empty, own-story-prompt-form.
  { id: "own-story-empty", hash: "people", fresh: true, click: [openOwnProfile.click, profileTab("About me")],
    steps: [{ scroll: ".about-story-editor" }], measure: [".about-story-editor", ".story-hint", ".story-add", ".story-add .button"] },
  { id: "own-story-prompt-form", hash: "people", fresh: true,
    click: [openOwnProfile.click, profileTab("About me"), ".story-add .button:first-child"],
    steps: [{ scroll: ".story-form" }], measure: [".story-form", ".story-prompts", ".story-choice", ".story-form-row"] },
  { id: "people-bars-idle-restored", hash: "people", fresh: true, wheel: { owner: "#main-content", button: ".app-shell > .options-fab" },
    wait: 3200, measure: [...shell] },
  { id: "person-posts-grid", devices: ["iphone", "ipad", "mac"], hash: "people", fresh: true, click: lena, measure: [".profile-view-controls", ...gridMeasure] },
  { id: "person-posts-list", hash: "people", fresh: true, click: [lena, profileGrid], measure: [".profile-view-controls", ".profile-posts-content", ".profile-posts-content .post-card"] },
  { id: "person-posts-controls-collapsed", hash: "people", fresh: true, click: [lena, profileGrid], wheel: { owner: "#context-pane", button: ".profile-view-controls .options-fab" }, measure: [...controlMeasure, ".profile-posts-content"] },
  { id: "person-posts-map", hash: "people", fresh: true, click: [lena, profileGrid, profileMap], measure: [".profile-view-controls", ".people-map", ".people-map-pin", ".people-map-cluster"] },
  { id: "person-events", hash: "people", fresh: true, click: [lena, profileEvents], measure: [".profile-view-controls", ".context-pane .map-wrap", ".context-pane .gathering"] },
  { id: "person-events-controls-collapsed", hash: "people", fresh: true, click: [lena, profileEvents], wheel: { owner: "#context-pane", button: ".profile-view-controls .options-fab" }, measure: [...controlMeasure, ".context-pane .map-wrap"] },
  { id: "person-events-map", hash: "people", fresh: true, click: [lena, profileEvents, profileMap], measure: [".profile-view-controls", ".context-pane .map-wrap", ".community-pin-label", ".community-cluster"] },
  { id: "share-profile", hash: "people", click: ".header-right .share", measure: [".share-profile", ".top-circle", ".bottom-circle", ".back-link", ".nfc", ".qr-card", ".profile-link", ".share-profile .portrait-wrap", ".share-profile h1", ".contact-methods button", ".select-sharing", ".meeting-request"] },
  { id: "people-add-contact-sheet", hash: "people", fresh: true, devices: ["iphone", "ipad", "mac"],
    click: ".add-fab", measure: ["dialog.add-contact-sheet", ".camera-area", ".scan-import-link", ".task-back"] },
  { id: "add_contact", hash: "add_contact", measure: [".camera-area", ".scan-guide", ".scan-instruction", ".search-area input", ".scan-import-link", ".or", ".manual-entry", ".task-back"] },
  { id: "contact-form-linkedin", hash: "add_contact", fresh: true, devices: ["iphone", "ipad", "mac"],
    steps: [{ fill: "input[placeholder='Search SocialHub username']", value: "https://www.linkedin.com/in/socialhub-example/?fromQR=1" },
      { click: 'role=button[name="Add LinkedIn socialhub-example"]' },
      { click: 'role=button[name="LinkedIn linked: socialhub-example"]' }],
    measure: [".contact-form .platforms", ".contact-form .platform-details"] },
  { id: "contact-form-mastodon", hash: "add_contact", fresh: true, devices: ["iphone", "ipad", "mac"],
    steps: [{ fill: "input[placeholder='Search SocialHub username']", value: "https://social.example.org/@robin" },
      { click: 'role=button[name="Add Mastodon @robin@social.example.org"]' },
      { click: 'role=button[name="Mastodon linked: @robin@social.example.org"]' }],
    measure: [".contact-form .platforms", ".contact-form .platform-details"] },
  { id: "contact-import-onboarding", path: "/profile", query: { view: "public" }, fresh: true,
    steps: [
      { click: 'role=button[name="Signup"s]' },
      { fill: 'role=textbox[name="Name"s]', value: "Robin Example" },
      { fill: 'role=textbox[name="Email"s]', value: "robin@example.test" },
      { click: 'role=button[name="Create demo profile"s]' },
      { click: 'role=button[name="Skip for now"s]', waitFor: 'dialog .signal-sources' },
    ], measure: ["dialog .signal-import h1", "dialog .signal-sources", "dialog .contact-import-privacy"] },
  { id: "post-composer-questionnaire", path: "/dev/preview/PostComposer", explicit: true, devices: ["iphone", "ipad", "mac"],
    query: { chrome: "0", variant: "questionnaire" }, click: ".composer-poll-edit",
    measure: [".bottom-sheet", ".post-poll-editor", ".post-poll-editor fieldset"] },
  { id: "chat-place-card", path: "/dev/preview/MessageBubble", explicit: true, devices: composerDevices,
    query: { chrome: "0", variant: "place" }, appleMaps: true,
    measure: [".bubble", ".chat-place-card", ".chat-place-address", ".chat-place-actions"] },
  { id: "chat-location-sheet", hash: "chats", explicit: true, devices: composerDevices,
    steps: [openVoiceChat, { click: ".composer-action-toggle" }, { click: 'role=button[name="Share a place"s]' },
      { click: 'role=button[name="Expand sheet"s]' }],
    measure: [".bottom-sheet", ".place-picker", ".bottom-sheet-footer"] },
  { id: "post-poll-voted", path: "/dev/preview/PostPoll", explicit: true, devices: ["iphone", "ipad", "mac"],
    query: { chrome: "0", variant: "firstBallot" },
    steps: [{ click: 'role=radio[name=/The Harbour/]' }, { click: 'role=radio[name=/Sunday/]' },
      { click: 'role=button[name="Submit answers"]', waitFor: 'text=Answers saved.' }],
    measure: [".post-poll", ".post-poll fieldset", ".poll-option"] },
  { id: "post-composer-audioClip", path: "/dev/preview/PostComposer", explicit: true, devices: ["iphone", "ipad", "mac"],
    query: { chrome: "0", variant: "audioClip" }, measure: [".composer-audio", ".composer-tools"] },
  { id: "post-audio-draft-inline", ...postAudioDraftReference, steps: postAudioDraftSteps },
  { id: "post-audio-draft-removed", ...postAudioDraftReference,
    steps: [...postAudioDraftSteps, { click: 'role=button[name="Remove audio clip"]' }] },
  { id: "post-audio-recorder", path: "/dev/preview/PostAudioRecorder", explicit: true, devices: ["iphone", "ipad", "mac"],
    query: { chrome: "0" }, measure: [".composer-record-audio"] },
  { id: "post-audio-playback", path: "/dev/preview/PostAudioPlayer", explicit: true, devices: ["iphone", "ipad", "mac"],
    query: { chrome: "0" }, click: 'role=button[name="Play audio clip"]', measure: [".post-audio", ".cf-transcript"] },
  { id: "posts-composer-more", path: "/dev/preview/PostComposer", query: { chrome: "0" }, explicit: true,
    click: ".composer-action-toggle", measure: [".composer-tools", ".composer-action-strip"] },
  { id: "chat-composer-tools", path: "/dev/preview/MessageComposer", query: { chrome: "0", variant: "toolbar" }, explicit: true,
    devices: ["iphone", "ipad", "mac"], click: ".composer-action-toggle", measure: [".composer-action-row", ".composer-action-strip"] },
  { id: "chats-composer-surface", hash: "chats", devices: composerDevices, explicit: true,
    steps: [openVoiceChat], measure: [".composer-wrap", ".composer-field-surface"] },
  { id: "chats-composer-surface-focus", hash: "chats", devices: composerDevices, explicit: true,
    steps: [openVoiceChat, { click: "[data-composer-input]" }], measure: [".composer-wrap", ".composer-field-surface"] },
  { id: "posts-composer-surface", hash: "posts", devices: composerDevices, explicit: true,
    measure: [".post-composer", ".composer-field-surface"] },
  { id: "posts-composer-surface-focus", hash: "posts", devices: composerDevices, explicit: true,
    steps: [{ click: ".post-composer textarea.composer-field-surface" }], measure: [".post-composer", ".composer-field-surface"] },
  { id: "posts-fullscreen-qr", path: "/dev/preview/PostMediaViewer", query: { chrome: "0", variant: "publicPost" }, explicit: true,
    click: ['role=button[name="Share"s]', ".post-share-qr"], measure: ["dialog.post-qr-fullscreen", ".post-qr-fullscreen svg"] },
  { id: "own-crosspost-details", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "ownCrossposts" },
    devices: composerDevices, explicit: true, click: 'role=button[name="Post details"s]',
    measure: ["dialog.report-dialog", ".crosspost-status", ".crosspost-status li", ".crosspost-platform-icon"] },
  { id: "post-audience-details", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "externalPost" }, explicit: true,
    click: 'role=button[name="Post details"s]', measure: ["dialog.report-dialog", ".crosspost-status"] },
  { id: "posts-latest-next", hash: "posts", fresh: true, explicit: true,
    click: [".latest-own-open", ".post-sheet-next"], measure: ["dialog.media-viewer", ".viewer-item"] },
  { id: "people-add-options", hash: "people", fresh: true,
    click: ".add-fab", measure: [".focus-menu-list", ".add-fab > svg"] },
  { id: "contact-import-people", hash: "people", fresh: true,
    click: [".add-fab", 'role=link[name="Import instead"s]'], measure: [".signal-import h1", ".signal-sources", ".contact-import-privacy"] },
  { id: "profile-screenshot-import", hash: "people", fresh: true,
    click: [".add-fab", 'role=link[name="Import instead"s]', 'role=button[name="Profile screenshot"s]'],
    measure: [".screenshot-import h1", ".screenshot-platform", ".screenshot-picker"] },
  { id: "contact-import-source", hash: "add_contact", fresh: true, click: ".scan-import-link",
    measure: [".signal-import h1", ".signal-sources"] },
  { id: "signal-import", hash: "add_contact", fresh: true, click: [".scan-import-link", 'role=button[name="Signal"s]'],
    measure: [".signal-import h1", ".signal-drop", ".signal-sample"] },
  { id: "signal-import-review", hash: "add_contact", fresh: true,
    click: [".scan-import-link", 'role=button[name="Signal"s]', ".signal-sample"],
    measure: [".signal-import h1", ".signal-summary", ".signal-results", ".signal-import footer"] },
  { id: "signal-import-complete", hash: "add_contact", fresh: true,
    click: [".scan-import-link", 'role=button[name="Signal"s]', ".signal-sample", ".signal-select-all", ".signal-import footer .signal-primary"],
    measure: [".signal-import h1", ".signal-import [role=status]"] },
  { id: "telegram-import", hash: "add_contact", fresh: true,
    click: [".scan-import-link", 'role=button[name="Telegram"s]'],
    measure: [".signal-import h1", ".signal-drop", ".signal-sample"] },
  { id: "telegram-import-review", hash: "add_contact", fresh: true,
    click: [".scan-import-link", 'role=button[name="Telegram"s]', ".signal-sample"],
    measure: [".signal-import h1", ".signal-summary", ".signal-results", ".signal-import footer"] },
  { id: "telegram-import-complete", hash: "add_contact", fresh: true,
    click: [".scan-import-link", 'role=button[name="Telegram"s]', ".signal-sample", ".signal-select-all", ".signal-import footer .signal-primary"],
    measure: [".signal-import h1", ".signal-import [role=status]"] },
  { id: "telegram-import-existing", hash: "add_contact", fresh: true,
    click: [".scan-import-link", 'role=button[name="Signal"s]', ".signal-sample",
      'label:has-text("Juniper Vale")', ".signal-import footer .signal-primary", ".signal-change-source",
      'role=button[name="Telegram"s]', ".signal-sample"],
    measure: [".signal-import h1", ".signal-summary", ".signal-results", ".signal-import footer"] },
  { id: "telegram-import-updated", hash: "add_contact", fresh: true,
    click: [".scan-import-link", 'role=button[name="Signal"s]', ".signal-sample",
      'label:has-text("Juniper Vale")', ".signal-import footer .signal-primary", ".signal-change-source",
      'role=button[name="Telegram"s]', ".signal-sample", 'label:has-text("Juniper Vale")', ".signal-import footer .signal-primary"],
    measure: [".signal-import h1", ".signal-import [role=status]", ".signal-import p"] },
  { id: "imported-messengers-profile", hash: "add_contact", fresh: true,
    click: [".scan-import-link", 'role=button[name="Telegram"s]', ".signal-sample", ".signal-select-all",
      ".signal-import footer .signal-primary", ".signal-change-source", 'role=button[name="Signal"s]',
      ".signal-sample", 'label:has-text("Juniper Vale")', ".signal-import footer .signal-primary",
      'role=button[name="Close"s]', 'role=link[name="Close add contact"s]',
      "role=button[name=\"View Juniper Vale's profile\"]"],
    measure: [".contact-header h1", ".contact-header .primary-action", ".channels"] },
  { id: "contact-data-recovery", hash: "people", fresh: true,
    click: ['.app-header button[aria-expanded]:visible', '[data-settings-group="data"]', 'role=link[name="Contact data recovery"]'],
    measure: [".signal-import h1", ".signal-import footer", ".signal-import p"] },
  { id: "contact-data-recovery-confirm", hash: "people", fresh: true,
    click: ['.app-header button[aria-expanded]:visible', '[data-settings-group="data"]', 'role=link[name="Contact data recovery"]', 'role=button[name="Reset imported contacts"]'],
    measure: [".signal-import h1", ".signal-import footer", ".signal-import p"] },
  { id: "contact-data-recovery-complete", hash: "people", fresh: true,
    click: ['.app-header button[aria-expanded]:visible', '[data-settings-group="data"]', 'role=link[name="Contact data recovery"]', 'role=button[name="Reset imported contacts"]', 'role=button[name="Remove imported contacts"]'],
    measure: [".signal-import h1", ".signal-import footer", ".signal-import [role=status]"] },
  // A SocialHub search result continues in the prefilled form (28 Nov 2026; native
  // ConnectFlowUITests.testConnectFlowScreenshots: contact-form-prefilled).
  { id: "contact-form-prefilled", hash: "add_contact", fresh: true, steps: [
    { fill: 'role=textbox[name="Search SocialHub username"]', value: "marco" },
    { click: ".results .person-result", waitFor: ".form-layer", wait: 1200 },
  ], measure: [".contact-form .top-circle", ".task-back", ".photo-circle", ".platforms", ".platform", ".fields input", ".save"] },
  // Scanner ↔ form halfway: the sheet held 240px up, real motion (native: the same drag held
  // with -SHRevealHold, add-contact-transition).
  { id: "add-contact-transition", hash: "add_contact", fresh: true, devices: ["iphone", "ipad"], motion: true,
    hold: { target: ".manual-entry button", dy: -240 },
    measure: [".add-view", ".camera-area", ".manual-entry", ".form-layer", ".task-back"] },
  { id: "contact-form", hash: "add_contact", click: ".manual-entry button", measure: [".contact-form .top-circle", ".task-back", ".photo-circle", ".photo-text", ".platforms", ".platform", ".fields input", ".place-add", ".place-add-hint", ".form-note", ".save-area", ".save"] },
  // Last: the page keeps its state across hash navigations, and the map choice would hide
  // the grid for the states above (people-filter switches back to the grid first).
  { id: "people-map", hash: "people", click: ".view-fab", measure: [...shell, ".people-map", ".people-map-pin", ".people-map-cluster", ".people-map-count", ".people-map-badge"] },
  // Where-we-met pins, the legend and the tap card (docs/specs/people-map.md; PeopleUITests
  // testWhereWeMetPinsCardAndLegend screenshots people-map-met, people-map-met-card).
  { id: "people-map-met", hash: "people", fresh: true, click: ".view-fab", measure: [".people-map", ".people-map-legend", ".people-map-legend button", ".people-map-pin.met", ".people-map-badge.met"] },
  { id: "people-map-met-card", hash: "people", fresh: true, click: [".view-fab", 'role=button[name="Lena, where you met"]'], measure: [".people-map-met-card", ".people-map-met-card .who", ".people-map-met-card .where", ".people-map-met-card .when", ".people-map-met-open"] },
  { id: "people-filter", hash: "people", devices: composerDevices, fresh: true, click: ".filter-fab", measure: [".filter-panel", ".filter-panel-header h2", ".filter-panel-header button", ".filter-search", ".filter-search input", ".filter-panel select", ".filter-panel .tabs button", ".interest-options span", ".filter-hint", ".filter-panel-footer .button"] },
  { id: "people-filter-setup", hash: "people", devices: composerDevices, fresh: true,
    steps: [
      { click: ".filter-fab" },
      { click: "text=Add your languages first to filter by languages" },
      { fill: ".people-filter-setup input", value: "English" },
      { click: ".people-setup-tabs button:last-child" },
      { click: "text=Copy from public" },
    ],
    measure: [".people-filter-setup", ".people-setup-tabs", ".people-filter-setup input"] },
  // A contact saved through the form (same entries as ContactProfileUITests), then its
  // unified profile after the "saved" toast. Fresh reload: starts from an empty demo state.
  { id: "contact-profile", hash: "add_contact", fresh: true, steps: [
    { click: ".manual-entry button" },
    { fill: 'input[placeholder="Name"]', value: "Robin Example" },
    { fill: 'input[aria-label="Home address"]', value: "Berlin", wait: 2000 },
    { press: 'input[aria-label="Home address"]', key: "Enter" },
    { click: ".place-add" },
    { fill: 'input[aria-label="Where did you meet?"]', value: "Café Kranzler", wait: 3000 },
    { click: ".place-picker-results button" },
    { click: ".save", wait: 4000 },
  ], measure: [".back", ".header-circle", ".portrait-wrap", ".profile-header h1", ".lives-in", ".met-at", ".actions", ".side-action", ".primary-action", ".tabs", ".tabs button", ".profile-card-box", ".profile-card-box h2"] },
  // A contact saved with a generated photo (like ContactPhotoUITests'
  // -SHTestContactPhoto), back in the People grid: its card shows the photo, not initials.
  { id: "people-contact-photo", hash: "add_contact", fresh: true, steps: [
    { click: ".manual-entry button" },
    { upload: 'input[type="file"][aria-label="Take or choose a photo of you two"]', waitFor: ".contact-image-crop" },
    { click: 'role=button[name="Use this photo"]' },
    { fill: 'input[placeholder="Name"]', value: "Robin Example" },
    { fill: 'input[aria-label="Home address"]', value: "Berlin", wait: 2000 },
    { press: 'input[aria-label="Home address"]', key: "Enter" },
    { click: ".save", wait: 2000 },
    { click: "button[aria-label='Back to people']", wait: 1500 },
    { scroll: "button[aria-label=\"View Robin Example's profile\"]", wait: 1000 },
  ], measure: [...shell, ...heading, ".people-grid", ".profile-card", ".profile-card .identity strong", ".profile-card img.portrait"] },
];
for (const id of ["people", "events", "spaces", "chats", "posts", "profile"]) {
  const normal = STATES.find((state) => state.id === id);
  STATES.push({ ...normal, id: `media-off-${id}`, media: "none", fresh: true });
}
STATES.push({ id: "media-off-video", hash: "posts", media: "none", fresh: true,
  click: '[data-post-id="studio-motion"] button[aria-label="Open video fullscreen"]',
  measure: [".media-viewer", "[data-media-placeholder='video']", ".media-actions"] });
STATES.push({ id: "media-off-expanded-clip", hash: "posts", media: "none", fresh: true,
  click: '[data-post-id="demo-post-ink-in-motion"] button[aria-label="Open video fullscreen"]',
  measure: [".media-viewer", "[data-media-placeholder='video']", ".media-actions"] });

const guestMeasures = [".guest-intro", ".guest-intro h1", ".guest-intro > button",
  ".guest-profile-grid", ".header-left button", ".bottom-nav"];
// These states use the real staging web app, selected explicitly through --only.
const guestDevices = ["iphone", "ipad", "ipad-landscape", "mac"];
STATES.push(
  { id: "guest-people", hash: "people", devices: guestDevices, explicit: true, measure: guestMeasures },
  { id: "guest-public-profile-posts", hash: "people", devices: guestDevices, explicit: true,
    click: ".people-grid .profile-card:not(:has(.dummy-label))",
    measure: [".profile-header", ".profile-header .actions", ".bottom-nav"] },
  { id: "guest-signup", hash: "people", devices: guestDevices, explicit: true,
    click: ".guest-intro > button", measure: [".ag-guest-dialog", ".ag-guest-close", ".ag-tabs", ".ag-form"] },
  { id: "guest-comments", hash: "posts", devices: ["iphone", "ipad"], explicit: true,
    click: '[data-post-id="repair-cafe-update"] [data-post-action="comments"]',
    steps: [{ scroll: '[data-post-id="repair-cafe-update"] .comment-signup' }],
    measure: [".comments", ".comment-signup"] },
  { id: "guest-sync", hash: "add_contact", devices: guestDevices, explicit: true,
    steps: [
      { click: 'role=button[name="Add a contact manually"]' },
      { fill: 'role=textbox[name="Name"][exact=true]', value: "Robin Example" },
      { click: 'role=button[name="Save contact"]', waitFor: 'role=button[name="Back to people"]' },
      { click: 'role=button[name="Back to people"]', waitFor: 'role=button[name="Sign up to sync"]' },
    ], measure: [...guestMeasures, ".guest-sync-note"] },
);

// Demo filler (28 Nov 2026): a sample event, space and profile with their actions off and the
// small hint (staging web app, guests; accounts see the same filler after their real data).
// Apple: SocialHubUITests/DemoFillerUITests.swift.
STATES.push(
  { id: "dummy-event-detail", hash: "events", devices: ["iphone", "ipad"], explicit: true,
    click: 'role=button[name="View Neurodivergent Crafting Night, dummy entry"]',
    measure: [".event-rsvp", ".dummy-label", ".dummy-hint"] },
  { id: "dummy-space-detail", hash: "spaces", devices: ["iphone", "ipad"], explicit: true,
    click: '.collection-card-list button[data-component="GatheringCard"]',
    measure: [".sc-spacespage.save", ".dummy-label", ".dummy-hint"] },
  { id: "dummy-profile", hash: "people", devices: ["iphone", "ipad"], explicit: true,
    click: '[data-person-id="lena"] .profile-card',
    measure: [".portrait-wrap .dummy-label-overlay", ".dummy-hint"] },
);

// Guest profile, consent, share, requests, banners and legal pages (27 Nov 2026). The first
// four use the staging web app like the guest states above; requests and banners need
// incoming requests, so they use the component previews (local dev server) with the same
// fixture names as SocialHubUITests (river_jo, mika_42, sam); legal-terms is the /legal page.
const consentSteps = [
  { fill: '.local-profile-form input[name="name"]', value: "Mika" },
  { click: ".local-profile-consent input" },
  { click: 'role=button[name="Continue"]', wait: 1200 },
];
const guestSocialDevices = ["iphone", "ipad"];
const billingDevices = ["iphone-mini", "iphone", "iphone-promax", "ipad", "mac"];
STATES.push(
  { id: "guest-profile-button", hash: "people", devices: guestSocialDevices, explicit: true,
    measure: [".header-right .my-profile", ".my-profile .profile-icon", ".header-right .share"] },
  { id: "guest-consent-sheet", hash: "people", devices: guestSocialDevices, explicit: true,
    click: ".header-right .my-profile",
    measure: [".local-profile-sheet", ".local-profile-form h2", ".local-profile-field input", ".local-profile-consent", ".local-profile-actions .button", ".local-profile-login"] },
  { id: "guest-profile-choice", hash: "people", devices: [...guestSocialDevices, "mac"], explicit: true,
    click: ".header-right .my-profile",
    measure: [".local-profile-sheet", ".local-profile-actions .button", ".local-profile-login"] },
  { id: "guest-profile-login", hash: "people", devices: [...guestSocialDevices, "mac"], explicit: true,
    click: ".header-right .my-profile", steps: [{ click: ".local-profile-login", waitFor: ".ag-form" }],
    measure: [".ag-guest-dialog", ".ag-guest-heading", ".ag-tabs", ".ag-form"] },
  { id: "guest-own-profile", hash: "people", devices: guestSocialDevices, explicit: true,
    click: ".header-right .my-profile", steps: consentSteps,
    measure: [".portrait.person-glyph", ".profile-page h1", ".profile-page [role=tab]"] },
  { id: "guest-share", hash: "people", devices: guestSocialDevices, explicit: true,
    click: ".header-right .share", steps: [...consentSteps.slice(0, -1), { ...consentSteps.at(-1), waitFor: ".qr-card img" }],
    measure: [".qr-card", "p.nfc", ".portrait-icon", 'h1[data-component="ShareProfile"]'] },
  { id: "people-request-cards", path: "/dev/preview/RequestCards", query: { chrome: "0" },
    devices: guestSocialDevices, explicit: true, measure: [".request-cards", ".request-card", ".request-button.reject", ".request-button.accept", ".request-position", ".request-peek"] },
  { id: "share-invite", hash: "people", devices: guestSocialDevices, explicit: true,
    click: ".header-right .share", measure: [".qr-card", ".invite-pill", ".invite-reset", ".portrait-wrap", 'h1[data-component="ShareProfile"]', ".pending-circle-button"] },
  { id: "guest-banner", path: "/dev/preview/NotificationBanner", query: { chrome: "0", variant: "request" },
    devices: guestSocialDevices, explicit: true, measure: [".notification-stack", ".notification-banner", ".notification-text", ".notification-close"] },
  { id: "guest-banner-stack", path: "/dev/preview/NotificationBanner", query: { chrome: "0", variant: "stack" },
    devices: guestSocialDevices, explicit: true, measure: [".notification-banner", ".notification-peek", ".notification-count"] },
  { id: "legal-terms", path: "/legal/terms", devices: guestSocialDevices, explicit: true,
    measure: [".legal-document", ".legal-document h1", ".legal-document h2", ".legal-document p"] },
);

// Media sync (docs/specs/media-sync.md, 6 Dec 2026): the demo's generated media-sync fixtures
// (`?media-demo=native`; Apple `-SHMediaSyncPreview`). Native: MediaSyncUITests (same names:
// chat-media-not-available, chat-media-requested, chat-media-unknown-sender, settings-storage,
// chats-media-transfer — the last is native-only, so it has no web state).
STATES.push(
  { id: "chat-media-unknown-sender", path: "/", query: { "media-demo": "native", chat: "spokeandsteel.cc" }, hash: "chats",
    devices: composerDevices, fresh: true, explicit: true,
    measure: ['[role="log"][aria-label="Messages"]', ".cm-tile", ".cm-tile button"] },
  { id: "chat-media-requested", path: "/", query: { "media-demo": "native", chat: "Lena" }, hash: "chats",
    devices: composerDevices, fresh: true, explicit: true,
    measure: ['[role="log"][aria-label="Messages"]', '.cm-tile[data-state]'] },
  { id: "chat-media-not-available", path: "/", query: { "media-demo": "web-only", chat: "Lena" }, hash: "chats",
    devices: composerDevices, fresh: true, explicit: true,
    measure: ['[role="log"][aria-label="Messages"]', '.cm-tile[data-state]'] },
  { id: "settings-storage", path: "/", query: { "media-demo": "native" }, hash: "people",
    devices: composerDevices, fresh: true, explicit: true,
    steps: [{ click: 'button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible' },
      { click: 'role=button[name="Storage & data"]', waitFor: 'role=list[name="Storage by chat"]' }],
    measure: ['[role="dialog"][aria-label="Settings"]', 'role=list[name="Storage by chat"]', 'role=list[name="Largest files"]'] },
);

// Device-owned chat history (docs/specs/chat-history.md, 11 Dec 2026): Settings → Backups,
// the backup key shown once, "Bring your chat history" and its code, and the chat
// list banner after signing in on a new device (`seed` keeps the web's prompt flag; Apple
// `-SHHistorySetupDue`). Native: ChatHistoryUITests (same state names).
const openHistorySettings = [
  { click: 'button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible' },
  { click: 'role=button[name="Backups"]', waitFor: '[data-component="ChatHistorySettings"]' },
];
STATES.push(
  { id: "settings-chat-history", path: "/", hash: "people", devices: composerDevices, fresh: true, explicit: true,
    steps: openHistorySettings,
    measure: ['[data-component="ChatHistorySettings"]', '.history-browser', 'role=switch[name="Keep an encrypted backup on our server"]'] },
  { id: "chat-history-key", path: "/", hash: "people", devices: composerDevices, fresh: true, explicit: true,
    steps: [...openHistorySettings, { click: 'role=button[name="Save a backup file"]', waitFor: 'role=dialog[name="Your backup key"]' }],
    measure: ['role=dialog[name="Your backup key"]', '.history-key code'] },
  { id: "chat-history-setup", path: "/", hash: "people", devices: composerDevices, fresh: true, explicit: true,
    steps: [...openHistorySettings, { click: 'role=button[name="Bring history to this browser"]', waitFor: 'role=dialog[name="Bring your chat history"]' }],
    measure: ['role=dialog[name="Bring your chat history"]', '.history-choice'] },
  { id: "chat-history-code", path: "/", hash: "people", devices: composerDevices, fresh: true, explicit: true,
    steps: [...openHistorySettings, { click: 'role=button[name="Bring history to this browser"]', waitFor: 'role=dialog[name="Bring your chat history"]' },
      { click: 'role=button[name=/From another device/]', waitFor: 'role=dialog[name="Approve on your other device"]' }],
    measure: ['role=dialog[name="Approve on your other device"]', '.history-code.big'] },
  { id: "chats-history-banner", path: "/", hash: "chats", devices: composerDevices, fresh: true, explicit: true,
    seed: { "socialhub-history-setup": "due" },
    measure: ['role=region[name="Chat history"]'] },
);

// GDPR (28 Nov 2026): the imprint page, the settings menu with the four legal links and "Your
// data", and the export and delete dialogs. Native: PrivacyUITests (same state names).
const openSettings = { click: 'button[aria-label="Open menu"]:visible, button[aria-label="Open settings"]:visible', waitFor: ".settings-groups" };
const openRefinedSettings = { ...openSettings, waitFor: "[data-settings-group]" };
const settingsGroup = (id, waitFor) => ({ click: `[data-settings-group="${id}"]`, waitFor: waitFor ?? `[data-settings-page="${id}"]` });
STATES.push(
  { id: "legal-imprint", path: "/legal/imprint", devices: guestSocialDevices, explicit: true,
    measure: [".legal-document", ".legal-document h1", ".legal-document h2", ".legal-document p"] },
  { id: "legal-privacy-csam", hash: "people", devices: composerDevices, explicit: true,
    steps: [openSettings, settingsGroup("legal"),
      { click: 'role=link[name="Privacy Policy"]', waitFor: 'dialog[aria-label="Privacy Policy"]' },
      { scroll: "#known-child-sexual-abuse-material" }],
    measure: ["#known-child-sexual-abuse-material", "#known-child-sexual-abuse-material + p"] },
  // Settings → Reply reminders (ChatRemindersUITests `reply-reminders-settings`).
  { id: "reply-reminders-settings", hash: "chats", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("notifications")],
    measure: [".reminder-settings", ".reminder-settings select", ".reminder-settings .note"] },
  // Birthdays (docs/specs/birthdays.md; native OwnBirthdayUITests `own-birthday`, `birthday-reminders-setting`).
  { id: "own-birthday", hash: "people", fresh: true, click: [openOwnProfile.click, profileTab("About me")],
    steps: [{ scroll: ".own-birthday" }], measure: [".own-birthday", ".own-birthday h2", ".own-birthday select", ".own-birthday .note"] },
  { id: "birthday-reminders-setting", hash: "chats", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("notifications")],
    measure: [".own-birthday", ".own-birthday-check", ".own-birthday .note"] },
  // Settings (28 Nov 2026): the groups with icons, and the Legal page (native SettingsMenuUITests).
  { id: "privacy-menu", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings],
    measure: [".settings-groups", ".settings-row", ".settings-row .settings-icon"] },
  { id: "settings-legal", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("legal")],
    measure: [".settings-back", ".settings-title", ".menu-legal a"] },
  // Settings → Account in the refined design (docs/specs/account-page.md; native RefinedAccountUITests).
  { id: "refined-account", path: "/", query: { design: "refined" }, hash: "people", devices: composerDevices, fresh: true, explicit: true,
    steps: [openRefinedSettings, settingsGroup("account")], measure: ["[data-account-section]", ".settings-row"] },
  ...["username", "email", "download", "keep", "allowed", "ask", "delete"].map((page) => (
    { id: `refined-account-${page}`, path: "/", query: { design: "refined" }, hash: "people", devices: composerDevices, fresh: true, explicit: true,
      steps: [openRefinedSettings, settingsGroup("account"), settingsGroup(page)], measure: [".account-page", ".account-main", ".account-input"] })),
  // Settings → Billing (14 Dec 2026; the group id stays `plan` for Stripe's return URLs): the
  // demo's Plus on the launch promo, Free, the promo's last week, usage and the App Store case
  // (native PlansUITests); compare the current-plan card, usage and the tier limits.
  { id: "settings-billing", hash: "people", devices: billingDevices, explicit: true, steps: [openSettings, settingsGroup("plan")],
    measure: [".settings-back", ".settings-title", ".plans-current", ".plans-usage", ".plans-tier"] },
  { id: "settings-billing-yearly", hash: "people", devices: billingDevices, explicit: true,
    steps: [openSettings, settingsGroup("plan"), { click: '[data-interval="year"]' },
      { click: 'role=button[name="Show Max"]', waitFor: '.plans-dot[aria-current="true"][aria-label="Show Max"]' }],
    measure: [".plans-toggle", ".plans-tier[data-tier=max]", ".plans-dots", ".plans-notice"] },
  { id: "settings-billing-free", hash: "people", query: { "demo-plan": "free" }, devices: guestSocialDevices, explicit: true, fresh: true,
    steps: [openSettings, settingsGroup("plan")], measure: [".settings-back", ".settings-title", ".plans-current", ".plans-tier"] },
  { id: "settings-billing-promo-ending", hash: "people", query: { "demo-plan": "promo-ending" }, devices: guestSocialDevices, explicit: true, fresh: true,
    steps: [openSettings, settingsGroup("plan")], measure: [".plans-current", ".plans-promo-ending"] },
  { id: "settings-billing-usage", path: "/dev/preview/PlansSettings", query: { chrome: "0", variant: "usage" }, devices: guestSocialDevices, explicit: true,
    measure: [".plans-current", ".plans-usage", ".plans-usage-row", ".plans-tier"] },
  { id: "settings-billing-apple", path: "/dev/preview/PlansSettings", query: { chrome: "0", variant: "apple" }, devices: guestSocialDevices, explicit: true,
    measure: [".plans-current", "[data-plans-app-store]", ".plans-tier"] },
  // The upgrade sheet (Free account publishing) and the launch promo's welcome note (native
  // UpgradeSheetUITests); the bottom sheet over blurred content, its glyphs and the price choice.
  { id: "upgrade-sheet-post", path: "/dev/preview/UpgradeSheet", query: { chrome: "0" }, devices: guestSocialDevices, explicit: true,
    measure: ["dialog.upgrade-sheet", ".bottom-sheet-header h2", ".upgrade-every", ".upgrade-plan", ".upgrade-recommended", ".upgrade-why", ".upgrade-interval", ".upgrade-continue"] },
  { id: "upgrade-sheet-pro", path: "/dev/preview/UpgradeSheet", query: { chrome: "0", variant: "pro" }, devices: guestSocialDevices, explicit: true,
    measure: ["dialog.upgrade-sheet", ".upgrade-plan", ".upgrade-continue"] },
  { id: "upgrade-sheet-yearly", path: "/dev/preview/UpgradeSheet", query: { chrome: "0", variant: "yearly" }, devices: guestSocialDevices, explicit: true,
    measure: ["dialog.upgrade-sheet", ".upgrade-interval", ".upgrade-saving", ".upgrade-plan-price"] },
  { id: "upgrade-sheet-horizon", path: "/dev/preview/UpgradeSheet", query: { chrome: "0", variant: "horizon" }, devices: guestSocialDevices, explicit: true,
    measure: ["dialog.upgrade-sheet", ".bottom-sheet-header h2", ".upgrade-lead", ".upgrade-plan"] },
  { id: "upgrade-sheet-composer", hash: "posts", query: { "demo-plan": "free" }, devices: composerDevices, explicit: true, fresh: true,
    steps: [{ fill: '#main-content .post-composer textarea', value: 'My first post' }, { click: '#main-content .post-composer button[type="submit"]', waitFor: "dialog.upgrade-sheet" }],
    measure: ["dialog.upgrade-sheet", ".bottom-sheet-header h2"] },
  { id: "plan-welcome", path: "/dev/preview/PlanWelcomeSheet", query: { chrome: "0" }, devices: billingDevices, explicit: true,
    measure: ["dialog.plan-welcome-sheet", ".bottom-sheet-header h2", ".plan-welcome-benefits", ".plan-welcome-timeline", ".plan-welcome-actions"] },
  { id: "settings-summary-model", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("ai")] },
  { id: "settings-appearance", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("appearance")],
    measure: [".settings-back", ".settings-title", ".settings-page select"] },
  { id: "settings-language-german", hash: "people", devices: composerDevices, explicit: true, fresh: true,
    steps: [openSettings, settingsGroup("appearance"), { click: '[data-language-value="de"]', waitFor: 'html[lang="de"]' }],
    measure: [".settings-back", ".settings-title", "[data-language-setting]"] },
  // Removal requests (DSA Art. 16; docs/specs/removal-requests.md): Apple RemovalRequestUITests.
  { id: "settings-removal", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("removal")],
    measure: [".settings-back", ".settings-title", ".removal-reason", ".removal-field textarea"] },
  { id: "privacy-export", hash: "people", devices: guestSocialDevices, explicit: true,
    steps: [openSettings, settingsGroup("data"), { click: 'role=button[name="Export my data"]', waitFor: ".privacy-dialog h2" }],
    measure: [".privacy-dialog", ".privacy-dialog h2", ".privacy-dialog p", ".privacy-actions .button"] },
  // Message requests and People (docs/specs/message-requests.md; native MessageRequestsUITests).
  // One request stack (docs/specs/message-requests.md "One request stack"; native PeopleRequestsView,
  // MessageRequestsUITests): the message request first with "1 of 4", its "…" menu, the Block/Report
  // follow-up right after a decline, and a "says you've met" card with where and when.
  { id: "people-message-request-card", path: "/dev/preview/PeopleRequests", query: { chrome: "0" },
    devices: guestSocialDevices, explicit: true, measure: [".request-cards", ".request-card", ".request-button.reject", ".request-button.accept", ".message-request-text", ".request-options", ".request-position", ".request-peek"] },
  { id: "people-requests-menu", path: "/dev/preview/PeopleRequests", query: { chrome: "0" },
    devices: guestSocialDevices, explicit: true, click: ".request-options", measure: [".request-card", ".request-options", ".focus-menu-list", ".focus-menu-item"] },
  { id: "people-requests-follow-up", path: "/dev/preview/PeopleRequests", query: { chrome: "0" },
    devices: guestSocialDevices, explicit: true, click: ".request-button.reject", measure: [".request-card", ".request-follow-up", ".request-follow-up .button", ".request-position"] },
  { id: "people-requests-says-met", path: "/dev/preview/PeopleRequests", query: { chrome: "0", variant: "meet" },
    devices: guestSocialDevices, explicit: true, measure: [".request-cards", ".request-card", ".request-met-where", ".request-options", ".request-position"] },
  { id: "request-chat-composer", path: "/dev/preview/RequestComposer", query: { chrome: "0" },
    devices: guestSocialDevices, explicit: true, measure: [".request-composer", ".request-composer-note"] },
  { id: "request-chat-waiting", path: "/dev/preview/RequestComposer", query: { chrome: "0", variant: "waiting" },
    devices: guestSocialDevices, explicit: true, measure: [".request-composer-note.waiting"] },
  // Rough last seen (docs/specs/last-seen.md): the one-to-one chat header and the Privacy switch.
  // Native: LastSeenUITests (chat-last-seen, settings-last-seen).
  { id: "chat-last-seen", hash: "chats", devices: composerDevices, explicit: true, fresh: true,
    steps: [{ click: 'role=button[name=/^Open conversation with Christopher/]', waitFor: '[data-testid="chat-last-seen"]' }],
    measure: [".partner-text", ".chat-last-seen"] },
  { id: "settings-last-seen", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("privacy")],
    measure: ['[data-component="LastSeenSettings"]', '[data-component="LastSeenSettings"] .toggle-row', '[data-component="LastSeenSettings"] .note'] },
  { id: "settings-message-requests", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("privacy")],
    measure: [".message-request-settings", ".message-request-settings .toggle-row", ".message-request-settings .note"] },
  { id: "privacy-delete", hash: "people", devices: guestSocialDevices, explicit: true,
    steps: [openSettings, settingsGroup("delete", ".privacy-dialog h2")],
    measure: [".privacy-dialog", ".privacy-list li", ".privacy-field input", ".privacy-actions .button"] },
  { id: "privacy-delete-done", hash: "people", devices: guestSocialDevices, explicit: true, fresh: true,
    steps: [openSettings, settingsGroup("delete", ".privacy-dialog h2"),
      { fill: ".privacy-field input", value: "DELETE" },
      { click: ".privacy-dialog button[type=submit]", waitFor: 'role=button[name="Start over"]' }],
    measure: [".privacy-dialog", ".privacy-dialog h2", ".privacy-dialog p", ".privacy-actions .button"] },
  // Settings → Security (7 Dec 2026, docs/specs/account-security.md). Native: SecuritySettingsUITests.
  { id: "security-settings", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("security")],
    measure: [".security-settings h3", ".security-devices li", ".security-devices .this-device", ".security-settings .button"] },
  { id: "security-signout-confirm", hash: "people", devices: guestSocialDevices, explicit: true,
    steps: [openSettings, settingsGroup("security"), { click: 'role=button[name="Sign out iPhone"]', waitFor: ".privacy-dialog h2" }],
    measure: [".privacy-dialog", ".privacy-dialog h2", ".privacy-dialog p", ".privacy-actions .button"] },
  { id: "app-lock-settings", hash: "people", devices: guestSocialDevices, explicit: true,
    steps: [openSettings, settingsGroup("security"), { click: 'role=switch[name="Lock SocialHub"]', waitFor: ".security-pin" }],
    measure: [".security-select select", ".security-pin input", ".security-settings .toggle-row"] },
);

// Post options, reports and moderation notes (27 Nov 2026). Bare component previews (local dev
// server) with the fixture posts; the native PostActionsUITests take the same names in the app
// (craft-night for the menu and report, the latest own post for delete and the blocked note).
STATES.push(
  { id: "post-options-menu", path: "/dev/preview/PostCard", query: { chrome: "0" }, devices: guestSocialDevices, explicit: true,
    click: ".post-options", measure: [".post-options", ".chat-actions-menu", ".chat-menu-item"] },
  // The older report dialog (profiles, messages, events and projects); posts and comments use the
  // report sheet since 30 Nov 2026 (post-report-sheet-* below).
  { id: "post-report-dialog", path: "/dev/preview/ReportDialog", query: { chrome: "0" }, devices: guestSocialDevices, explicit: true,
    steps: [{ click: '.report-reason input[value="spam"]' }],
    measure: [".report-dialog", ".report-dialog h2", ".report-dialog legend", ".report-reason", ".report-note textarea", ".report-disclosure", ".report-actions .button"] },
  { id: "post-delete-dialog", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "ownBlocked" }, devices: guestSocialDevices, explicit: true,
    click: ".post-options", steps: [{ click: 'role=menuitem[name="Delete post"]', waitFor: ".report-dialog h2" }],
    measure: [".report-dialog", ".report-dialog h2", ".report-disclosure", ".report-actions .button"] },
  { id: "post-blocked-note", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "ownBlocked" }, devices: guestSocialDevices, explicit: true,
    measure: [".post-status", ".post-status strong", ".post-status a", ".post-options"] },
  { id: "legal-guidelines", path: "/legal/guidelines", devices: guestSocialDevices, explicit: true,
    measure: [".legal-document", ".legal-document h1", ".legal-document h2", ".legal-document p"] },
);

// Moderation UI (30 Nov 2026; docs/specs/posting.md "Strikes", "Reports", "Editing", "Comments",
// "Paid partnership"; tests/components/moderation-ui.spec.ts, tests/flows/moderation.spec.ts).
// Bare component previews (local dev server, ReportSheet/PostEditDialog/PostCard.preview.ts
// variants) and the own school-of-sardines post with its comments; the native ModerationUITests
// and PostActionsUITests take the same names (report sheets from the fixture demo's flows, card
// states with `-SHModerationPreview card|removed`, comments with `-SHOpenURL`).
const reportSheetMeasure = [".report-sheet", ".report-sheet h2", ".report-sheet-hint", ".report-sheet-category", ".report-sheet-note",
  ".report-sheet-answer", ".report-sheet-stored", ".report-sheet-actions .button", ".report-sheet-done"];
const editDialogMeasure = [".post-edit-dialog", ".post-edit-dialog h2", ".post-edit-dialog textarea", ".post-edit-place-label",
  ".post-edit-place .button", ".report-disclosure", ".report-actions .button"];
const statementMeasure = [".statement", ".statement-decision", ".statement dt", ".statement dd", ".statement a", ".statement-appeal"];
STATES.push(
  { id: "profile-post-pinned", path: "/profile", devices: composerDevices, explicit: true, steps: [
    { click: 'role=tab[name="Posts"]' },
    { click: '[data-post-id="my-workbench-update"] button[aria-label="Post options"]' },
    { click: 'role=menuitem[name="Pin to profile"]', waitFor: ".profile-pinned-posts" },
    { scroll: ".profile-pinned-posts" },
  ], measure: [".profile-pinned-posts", ".profile-pinned-posts h2", ".profile-pinned-posts .post-card"] },
  ...["encrypted", "removed", "allowed", "stored", "receipt", "expiredReceipt"].map((variant) => ({
    id: `post-report-sheet-${variant}`, path: "/dev/preview/ReportSheet", query: { chrome: "0", variant },
    devices: guestSocialDevices, explicit: true, measure: reportSheetMeasure,
  })),
  { id: "post-edit-dialog", path: "/dev/preview/PostEditDialog", query: { chrome: "0" }, devices: guestSocialDevices, explicit: true,
    measure: editDialogMeasure },
  { id: "post-edit-dialog-blocked", path: "/dev/preview/PostEditDialog", query: { chrome: "0", variant: "blocked" },
    devices: guestSocialDevices, explicit: true, measure: [...editDialogMeasure, ".post-edit-blocked", ...statementMeasure] },
  ...["expired", "engagementLocked", "meaningChanged"].map((variant) => ({
    id: `post-edit-dialog-${variant}`, path: "/dev/preview/PostEditDialog", query: { chrome: "0", variant },
    devices: guestSocialDevices, explicit: true, steps: [
      { fill: 'role=textbox[name="Post text"]', value: "Meet for tea on Sunday." },
      { click: 'role=button[name="Save"]', waitFor: ".report-error" },
    ], measure: [...editDialogMeasure, ".report-error"],
  })),
  ...[["post-edit-history", "previousVersions"], ["post-edit-history-guest", "guestHistory"], ["post-edit-history-shared", "sharedHistory"]].map(([id, variant]) => ({
    id, path: "/dev/preview/PostCard", query: { chrome: "0", variant },
    devices: guestSocialDevices, explicit: true, steps: [
      { click: 'role=button[name="Post options"]' },
      { click: 'role=menuitem[name="Edit history"]', waitFor: ".post-edit-history ol" },
    ], measure: [".post-edit-history", ".post-edit-history h2", ".post-edit-history li"] })),
  { id: "post-card-edited-paid", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "editedPaid" }, devices: guestSocialDevices,
    explicit: true, measure: [".post-card .author", ".post-edited", ".post-paid-label", ".post-options"] },
  { id: "post-card-own-removed", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "ownRemoved" }, devices: guestSocialDevices,
    explicit: true, measure: [".post-status", ...statementMeasure] },
  { id: "post-card-own-paid-question", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "ownPaidQuestion" },
    devices: guestSocialDevices, explicit: true, measure: [".post-paid-question", ".post-paid-question strong", ".post-status-actions .button"] },
  { id: "post-comments-moderation", path: "/profile/own/posts/demo-post-school-of-sardines", query: { comments: "1" }, hash: "posts",
    devices: guestSocialDevices, fresh: true, explicit: true,
    measure: [".comments", ".comments .comment", ".comments .comment-options", ".comments a[data-comment-link]", ".comments .comment-link-plain"] },
  ...["flaggedImage", "suspendedReview", "paidQuestion"].map((variant) => ({
    id: `post-composer-${variant}`, path: "/dev/preview/PostComposer", query: { chrome: "0", variant },
    devices: guestSocialDevices, explicit: true,
    measure: [".post-composer", ".post-composer textarea", ".composer-restriction", ".composer-media-preview[data-flagged]",
      ".composer-tile-flag-remove", ".composer-flag-note", ".composer-paid", ".composer-paid button", ".composer-submit", ...statementMeasure],
  })),
  // Asking for notification permission in context (NotificationAskUITests; docs/specs/notification-permission.md).
  { id: "notification-ask-explain", path: "/dev/preview/NotificationAskCard", query: { chrome: "0" }, devices: guestSocialDevices,
    explicit: true, measure: [".notification-ask"] },
  { id: "notification-ask-remind", path: "/dev/preview/NotificationAskCard", query: { chrome: "0", variant: "remind" },
    devices: guestSocialDevices, explicit: true, measure: [".notification-ask"] },
  { id: "notification-ask-banner", path: "/dev/preview/NotificationAskBanner", query: { chrome: "0" }, devices: guestSocialDevices,
    explicit: true, measure: [".notification-ask-banner"] },
  // "Also post to…" through Buffer (CrosspostUITests; synthetic channels, crosspost-preview.ts).
  ...["crosspostPicker", "crosspostPublic", "crosspostPrivate", "photoLocation", "composerCompact"].map((variant) => ({
    id: `post-composer-${variant}`, path: "/dev/preview/PostComposer", query: { chrome: "0", variant },
    devices: variant === "composerCompact" ? composerDevices : guestSocialDevices, explicit: true,
    steps: (variant === "crosspostPicker" || variant === "composerCompact") ? [] : variant === "photoLocation" ? [{ click: "[aria-label=\"Add location\"]" }] : [{ click: ".post-composer textarea" }],
    measure: [".post-composer", ".crosspost-picker", ".crosspost-channel",
      ".crosspost-problems", ".composer-audience-sheet", ".composer-tools", ".composer-media-list", ".composer-crosspost-summary", ".composer-place", ".composer-submit"],
  })),

  { id: "post-composer-composerCompactSheet", path: "/dev/preview/PostComposer", query: { chrome: "0", variant: "composerCompact" },
    devices: composerDevices, explicit: true, steps: [{ click: ".composer-audience", waitFor: ".composer-audience-sheet[open]" }],
    measure: [".composer-audience-sheet", ".composer-audience-options button", ".crosspost-channel", ".report-actions"] },
  // Post answers like the server and flags the attached image or the text (PostComposerUITests
  // `flagImageOnPost`, `flagTextOnPost`).
  { id: "post-composer-flagImageOnPost", path: "/dev/preview/PostComposer", query: { chrome: "0", variant: "flagImageOnPost" },
    devices: guestSocialDevices, explicit: true,
    steps: [{ upload: '.post-composer input[data-post-attachment]', generatedPost: true, waitFor: ".composer-media-preview" },
      { click: ".composer-submit", waitFor: ".composer-media-preview[data-flagged]" }],
    measure: [".post-composer", ".composer-media-preview[data-flagged]", ".composer-tile-flag-remove", ".composer-flag-note", ".composer-blocked", ".composer-submit"] },
  { id: "post-composer-flagTextOnPost", path: "/dev/preview/PostComposer", query: { chrome: "0", variant: "flagTextOnPost" },
    devices: guestSocialDevices, explicit: true, steps: [{ click: ".composer-submit", waitFor: "[data-flag-note=\"text\"]" }],
    measure: [".post-composer", ".post-composer textarea", ".composer-flag-note", ".composer-blocked", ".composer-submit"] },
  // Settings → Account and profile → Moderation status (strikes are private: only there;
  // ModerationUITests `moderation-status`, `moderation-status-paused`).
  ...[["moderation-status", undefined], ["moderation-status-paused", "paused"], ["moderation-status-frozen", "frozen"]].map(([id, variant]) => ({
    id, path: "/dev/preview/ModerationStatus", query: { chrome: "0", ...(variant ? { variant } : {}) },
    devices: guestSocialDevices, explicit: true,
    measure: [".moderation-status", ".moderation-status h3", ".moderation-strikes > li", ".moderation-strike-head", ".moderation-next",
      "[data-restriction]", ".moderation-notices > li", ".moderation-rules", ...statementMeasure],
  })),
);

// Composer states for posting with media and moderation (28 Nov 2026). Bare component previews
// (local dev server, PostComposer.preview.ts variants); the native PostComposerUITests launch the
// same states with `-SHComposerPreview <variant>` and take the same names.
const composerStateMeasure = [".post-composer", ".post-composer textarea", ".composer-media-preview", ".composer-media-preparing",
  ".composer-tile-progress", ".composer-tile-label", ".composer-posting", ".composer-bar-large", ".composer-notice",
  ".composer-blocked strong", ".composer-flag-note", ".composer-restored", ".composer-held", ".composer-submit",
  ".composer-quota", ".composer-quota-reached", ".composer-count"];
// The quota note near the limit (2 or fewer new posts left today; quota, quotaPrivate), no note with
// plenty left (quotaPlenty, quotaPromo), a public video counting 5 photo units (quotaVideo) and the
// limit-reached notes (28 Nov 2026, note since 29 Nov 2026; docs/specs/subscriptions.md).
STATES.push(...["uploading", "preparingVideo", "posting", "checking", "blockedText", "publicPaused",
  "suspended", "restored", "held", "quota", "quotaPrivate", "quotaPlenty", "quotaPromo", "quotaVideo", "quotaReached",
  "quotaMediaReached"].map((variant) => ({
  id: `post-composer-${variant}`, path: "/dev/preview/PostComposer", query: { chrome: "0", variant },
  devices: guestSocialDevices, explicit: true, measure: composerStateMeasure,
})));

// Upload-time AI check of a public draft (29 Nov 2026; docs/specs/posting.md "AI labels",
// tests/components/post-composer-ai.spec.ts): the checking dot, the AI label with its hint, a Met
// draft without either, a failed check showing nothing. PostComposerUITests take the same names.
STATES.push(...["aiChecking", "aiLabelled", "aiDeclared", "aiPrivate", "aiFailed"].map((variant) => ({
  id: `post-composer-${variant}`, path: "/dev/preview/PostComposer", query: { chrome: "0", variant },
  devices: variant === "aiDeclared" ? composerDevices : guestSocialDevices, explicit: true,
  measure: [...composerStateMeasure, ".composer-tile-ai-checking", ".composer-tile-ai"],
})));

// Demo mode: after sharing one post the composer says nothing about the plenty left
// (PostComposerUITests testDemoComposerCountsTheFreePlanQuietly, light only).
STATES.push({ id: "post-composer-quota-demo", hash: "posts", devices: composerDevices, fresh: true,
  steps: [{ fill: "#main-content textarea", value: "Counting down." }, publishPost, { click: "#main-content textarea" }],
  measure: [...composerMeasure, ".composer-quota"] });

// Composer basics (29 Nov 2026; tests/components/post-composer-basics.spec.ts): the Post button
// disabled and as the filled main action, and the 2,200-character limit's alert. The native
// PostComposerUITests take the same names (light only).
const composerPreview = { path: "/dev/preview/PostComposer", query: { chrome: "0" }, devices: guestSocialDevices, explicit: true };
STATES.push(
  { id: "post-composer-basics-empty", ...composerPreview, measure: composerStateMeasure },
  { id: "post-composer-basics", ...composerPreview, steps: [{ fill: ".post-composer textarea", value: "Hello" }],
    measure: composerStateMeasure },
  { id: "post-composer-text-limit", ...composerPreview,
    steps: [{ fill: ".post-composer textarea", value: "a".repeat(2205) }], measure: composerStateMeasure },
);

// Who can see a post and share links (28 Nov 2026; one tap since 29 Nov 2026;
// tests/flows/posts-sharing.spec.ts). The
// native PostSharingUITests take the same names in the app: the latest own post (met, opened
// from its row) for the
// options menu, the audience dialog and the share link, craft-night (Marco's met post) for
// "only the author", the link opened (the author's profile with the post pinned) and an unknown
// link (the note in the Posts feed). `forget` clears the
// one-time warning first; Share makes the link at once with the warning beside it, "Got it"
// closes the warning; `followLink` opens the link shown in a field (the key stays in its
// fragment, like a person opening it).
const pinnedPost = "[data-own-post-open]";
const createShareLink = [openLatestOwn, { click: `${pinnedPost} [data-post-action="share"]`, waitFor: "[data-share-warning]" }];
const confirmShareLink = { click: '[data-share-warning] >> role=button[name="Got it"]', waitFor: ".post-share-link input" };
STATES.push(
  { id: "post-options-own-menu", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    steps: [openLatestOwn, { click: `${pinnedPost} .post-options` }], measure: [".chat-actions-menu", ".chat-menu-item"] },
  { id: "post-audience-dialog", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    steps: [openLatestOwn, { click: `${pinnedPost} .post-options` },
      { click: 'role=menuitem[name="Change who can see this"]', waitFor: ".report-dialog h2" },
      { click: '.audience-choice input[value="close"]' },
    ], measure: [".report-dialog", ".report-dialog h2", ".audience-choice", ".audience-choice small", ".report-disclosure", ".report-actions .button"] },
  { id: "post-share-one-tap-warning", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    forget: ["socialhub-share-link-warned"], steps: createShareLink,
    measure: [".post-share", ".post-share-link", ".post-share-qr", ".post-share-warning", ".post-share-warning p", ".post-share-warning-actions .button"] },
  { id: "post-share-link-active", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    forget: ["socialhub-share-link-warned"], steps: [...createShareLink, confirmShareLink],
    measure: [".post-share-link", ".post-share-qr", ".post-share-active", ".post-share-active .button", ".post-link-icon"] },
  ...[["event", "crafting", "events"], ["space", "xhain", "spaces"], ["project", "repair-library", "profile"]].map(([kind, id, hash]) => ({
    id: `share-${kind}`, query: { panel: `${kind}:${id}` }, hash, explicit: true, devices: composerDevices,
    steps: [{ click: kind === "project" ? '[data-component=ProjectDetail] >> role=button[name="Share"]' : 'role=button[name="Share"]', waitFor: ".share-modal" }],
    measure: [".share-modal", ".post-share-publish", ".post-share-recipients"],
  })),
  { id: "fullscreen-share", path: "/dev/preview/PostMediaViewer", query: { chrome: "0", variant: "portrait" },
    devices: composerDevices, explicit: true, steps: [{ click: 'role=button[name="Share"]', waitFor: ".post-share-qr" }],
    measure: [...viewerMeasure, ".comment-drawer", ".post-share-link-and-qr", ".post-share-recipients"] },
  { id: "fullscreen-report", path: "/dev/preview/PostMediaViewer", query: { chrome: "0", variant: "portrait" },
    devices: composerDevices, explicit: true, steps: [{ click: 'role=button[name="Post options"]' }, { click: 'role=menuitem[name="Report post"]', waitFor: ".report-dialog" }],
    measure: [".report-dialog", ".report-dialog h2"] },
  { id: "guest-public-map", path: "/dev/preview/pages/PostsPage", query: { chrome: "0", variant: "guest" },
    devices: composerDevices, explicit: true, steps: [{ click: '[data-post-id="guest-1"] [data-post-action="location"]', waitFor: ".focused-post-marker" }],
    measure: [".focused-post-marker", ".leaflet-container"] },
  { id: "guest-public-heading", path: "/dev/preview/pages/PostsPage", query: { chrome: "0", variant: "guest" },
    devices: composerDevices, explicit: true, measure: [...heading, ".post-location", ".crosspost-status"] },
  { id: "post-share-mutuals", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    click: '#main-content [data-post-id="craft-night"] [data-post-action="share"]', measure: [".post-share", ".post-share-recipients"] },
  { id: "shared-post-view", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    forget: ["socialhub-share-link-warned"], steps: [...createShareLink, confirmShareLink, { followLink: ".post-share-link input", waitFor: "[data-shared-note]" }],
    // The author's profile, Posts tab, with the shared post pinned at the top (8a85556).
    measure: [".profile-header h1", "[data-shared-visit]", "[data-shared-note]", "[data-shared-visit] .post-card", "[data-shared-visit] .post-text", '[data-post-id="my-community-note"]'] },
  { id: "shared-post-expired", path: "/s/demo_unknown-post___", devices: composerDevices, explicit: true,
    // The note at the top of the Posts feed, with Dismiss.
    measure: [".shared-visit-expired", ".shared-visit-expired h2", ".shared-visit-expired p", ".shared-visit-expired .text-button", "[data-pinned-post]"] },
);

// Names by audience and one audience icon language (29 Nov 2026; tests/flows/post-names.spec.ts,
// posts-sharing.spec.ts). The native ProfileUITests and PostSharingUITests take the same names:
// the own profile's private name with @username below, the author's own audience icon beside
// the name with the composer's audience picker open (same glyph per audience), the link icon
// while a share link is active (it opens the share panel with Stop sharing), and the Met /
// Close friend menu with its icons.
STATES.push(
  { id: "own-profile-name-handle", hash: "profile", fresh: true, explicit: true,
    measure: [".profile-header h1", "[data-profile-handle]", ".lives-in"] },
  { id: "post-own-icons", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    steps: [openLatestOwn], measure: [".post-own-icons", ".post-audience-icon", ".post-head-row"] },
  { id: "post-own-icons-picker", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    click: ".composer-audience", measure: [".composer-audience", ".composer-picker button"] },
  { id: "post-own-icons-link", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    forget: ["socialhub-share-link-warned"], steps: [...createShareLink, confirmShareLink,
      { click: `${pinnedPost} [data-post-action="share"]` }, { click: `${pinnedPost} [data-post-action="link"]`, waitFor: ".post-share-active" }],
    measure: [".post-own-icons", ".post-link-icon", ".post-share-active", ".post-share-active .button"] },
  { id: "profile-relation-icons", hash: "people", fresh: true, explicit: true, click: ".profile-card >> nth=1",
    steps: [{ click: ".relation-trigger", waitFor: ".relation-menu" }], measure: [".relation-trigger", ".relation-menu", ".relation-item", ".relation-item .audience-icon"] },
);

// Post places (29 Nov 2026; tests/flows/posts-place.spec.ts). The native PostPlaceUITests (and
// the Mac PostsDiscoveryUITests) take the same names in the app: tapping craft-night's place
// opens the Posts map close up with its pin highlighted, and an older own post's place opening
// the own profile's map. ("Show my older posts" is gone since 5 Dec 2026.)
STATES.push(
  { id: "post-place-map-focus", hash: "posts", devices: composerDevices, fresh: true, explicit: true,
    steps: [{ click: '#main-content [data-post-id="craft-night"] [data-post-action="location"]', waitFor: ".focused-post-marker" }],
    measure: [".people-map", ".focused-post-marker", ".focused-post-marker .people-map-pin", ".people-map-marker"] },
  // A place tapped in a profile's Posts tab opens that tab's own map (owner report, 29 Nov 2026):
  // an own older post opened by link, its pin highlighted with the excerpt open.
  { id: "post-place-profile-map", path: "/profile/own/posts/demo-post-balcony-morning", query: { comments: "0" }, hash: "posts",
    devices: composerDevices, fresh: true, explicit: true,
    steps: [{ click: '[data-post-id="demo-post-balcony-morning"] [data-post-action="location"]', waitFor: ".focused-post-tip" }],
    measure: [".people-map", ".focused-post-marker", ".focused-post-tip", ".people-map-marker"] },
);

// "Hide AI-generated media" (29 Nov 2026; tests/components/posts-ai-filter.spec.ts and
// tests/flows/posts-ai-filter.spec.ts). The native AiMediaFilterUITests take the same name with
// `-SHPostsPreview aiFilterPinned`: the count line and the latest own post collapsed.
STATES.push(
  { id: "posts-ai-filter-pinned", path: "/dev/preview/PostsOverview", query: { chrome: "0", variant: "aiFilterPinned" },
    devices: guestSocialDevices, explicit: true,
    measure: [".ai-hidden-note", ".ai-hidden-note .text-button", ".latest-own-collapsed", ".latest-own-collapsed .media-ai", latestOwnHeading] },
);

// Post media that could not be loaded (Marco, 12 Dec 2026): the card says so with Try again.
// The native PostMediaUnavailableUITests take the same name with `-SHPostsPreview mediaUnavailable`.
STATES.push(
  { id: "post-media-unavailable", path: "/dev/preview/PostsOverview", query: { chrome: "0", variant: "mediaUnavailable" },
    devices: guestSocialDevices, explicit: true,
    measure: [".post-media-unavailable", ".post-media-unavailable-note", ".post-media-retry"] },
);

// Paging, "Around you" and AI labels (28 Nov 2026). Bare component previews (local dev server);
// the native PostsPagingUITests take the same names in the app: the Posts feed and grid scrolled
// to the first break, and the AI preview posts (`-SHPostsPreview ai`, post-preview-media.ts).
const pagingMeasure = [".around-you", ".around-title", ".around-row-heading h3", ".around-link", ".around-cards", ".around-card",
  ".posts-more-button", ".group-title"];
const aiMeasure = [".media-badges", ".media-ai", ".post-attachment-badge", ".post-grid-play", "p.ai", ".viewer-ai"];
STATES.push(
  { id: "posts-paged", path: "/dev/preview/PostsOverview", query: { chrome: "0", variant: "paged" }, devices: guestSocialDevices,
    explicit: true, steps: [{ scroll: "[data-around-you]" }], measure: pagingMeasure },
  { id: "posts-paged-grid", path: "/dev/preview/PostsOverview", query: { chrome: "0", variant: "pagedGrid" }, devices: guestSocialDevices,
    explicit: true, steps: [{ scroll: "[data-around-you]" }], measure: [...pagingMeasure, ".post-grid-tile"] },
  { id: "around-you", path: "/dev/preview/AroundYou", query: { chrome: "0" }, devices: guestSocialDevices, explicit: true,
    measure: pagingMeasure },
  { id: "post-card-ai-photos", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "aiPhotos" }, devices: guestSocialDevices,
    explicit: true, measure: [".media-button", ...aiMeasure] },
  { id: "post-card-ai-video", path: "/dev/preview/PostCard", query: { chrome: "0", variant: "aiVideo" }, devices: guestSocialDevices,
    explicit: true, measure: [".media-button", ".play-symbol", ...aiMeasure] },
  { id: "post-grid-ai", path: "/dev/preview/PostGrid", query: { chrome: "0", variant: "ai" }, devices: guestSocialDevices,
    explicit: true, measure: [".post-grid-tile", ...aiMeasure] },
  { id: "post-viewer-ai", path: "/dev/preview/PostMediaViewer", query: { chrome: "0", variant: "ai" }, devices: guestSocialDevices,
    explicit: true, measure: [".viewer-close", ...aiMeasure] },
);

// Profile images (28 Nov 2026). Bare component previews (local dev server,
// ProfileImagePicker.preview.ts and ProfilePhotosStep.preview.ts variants; "default" is the
// preview without a variant); the native ProfileImagesUITests launch the same states with
// `-SHProfileImagePreview <variant>` / `-SHProfilePhotosStepPreview <variant>` and take the same names.
// Crop before upload (5 Dec 2026, docs/specs/profile-images.md): "cropping" and "repositioning"
// show the crop editor (ProfileCropEditor; Apple `ProfileCropEditor` in ProfileCropViews.swift).
const cropEditorMeasure = [".profile-crop-editor", ".pce-stage", ".pce-frame", ".pce-zoom", ".pce-zoom input"];
const profileImageMeasure = [".profile-image-picker", ".pip-avatar", ".pip-avatar img", ".pip-empty", ".pip-spinner",
  ".pip-body h3", ".pip-intro", ".pip-status", ".pip-error", ".pip-link", ".pip-actions .button", ".pip-note", ".pip-crop",
  ...cropEditorMeasure];
const variantQuery = (variant) => (variant === "default" ? { chrome: "0" } : { chrome: "0", variant });
STATES.push(...["default", "publicEmpty", "signup", "preparing", "cropping", "faceCrop", "repositioning", "checking", "noFace", "explicit",
  "guidelines", "invalid", "notAllowed", "unavailable", "suspended", "done", "publicDone"].map((variant) => ({
  id: `profile-image-picker-${variant}`, path: "/dev/preview/ProfileImagePicker", query: variantQuery(variant),
  devices: guestSocialDevices, explicit: true, measure: profileImageMeasure,
})));
STATES.push(
  { id: "public-profile-drawing", path: "/dev/preview/ProfileImagePicker", query: variantQuery("publicCropping"),
    devices: composerDevices, explicit: true, steps: [{ click: 'role=button[name="Draw"]', waitFor: ".drawing-surface" }],
    measure: [...profileImageMeasure, ".drawing-surface", ".drawing-tools"] },
  { id: "profile-background-drawing", path: "/dev/preview/ProfileBackgroundPicker", query: variantQuery("cropping"),
    devices: composerDevices, explicit: true, steps: [{ click: 'role=button[name="Draw"]', waitFor: ".drawing-surface" }],
    measure: [...cropEditorMeasure, ".drawing-surface", ".drawing-tools"] },
);
// Private name (28 Nov 2026): signup step 1 asks for it with the private photo; Edit profile shows
// it next to the username (ProfileNamesForm). Apple: `-SHProfilePhotosStepPreview <variant>` and
// `-SHProfileNamesPreview <variant>` in ProfileImagesUITests / PrivateNameUITests, same names.
const privateNameMeasure = [".private-name-field", ".pnf-label", ".pnf-input", ".pnf-help", ".pnf-error"];
STATES.push(...["default", "privateNamed", "privateFromGuest", "privateNameMissing", "privateSaving", "privateCropping", "privateChecking",
  "privateNoFace", "privateDone", "privateLockdown", "public", "publicChecking", "publicDone"].map((variant) => ({
  id: `profile-photos-step-${variant}`, path: "/dev/preview/ProfilePhotosStep", query: variantQuery(variant),
  devices: guestSocialDevices, explicit: true,
  measure: [".profile-photos-step", ".pps-progress", ".profile-photos-step h2", ".pps-lead", ".pps-later", ".pps-actions .button",
    ...privateNameMeasure, ...profileImageMeasure],
})));
// Lockdown mode (screens approved on 25 Dec 2026; docs/specs/lockdown.md), refined design: the
// states of LockdownSheet.preview.ts and LockdownNotice.preview.ts, and the Settings > Privacy row.
// Apple: `-SHLockdownSheetPreview <variant>` and LockdownUITests, same names.
const lockdownMeasure = [".lockdown-sheet", ".lockdown-tile", ".lockdown-limits li", ".lockdown-bar .main-button", ".lockdown-side"];
const refinedQuery = (variant) => ({ ...variantQuery(variant), design: "refined" });
const lockdownPlaces = { click: '[data-testid="lockdown-turn-on"]', waitFor: '[role="radiogroup"]' };
STATES.push(
  ...["default", "off", "busy"].map((variant) => ({
    id: `lockdown-sheet-${variant}`, path: "/dev/preview/LockdownSheet", query: refinedQuery(variant),
    devices: guestSocialDevices, explicit: true, measure: lockdownMeasure,
  })),
  ...["default", "comment", "like", "picture"].map((variant) => ({
    id: `lockdown-notice-${variant}`, path: "/dev/preview/LockdownNotice", query: refinedQuery(variant),
    devices: guestSocialDevices, explicit: true, measure: lockdownMeasure,
  })),
  { id: "lockdown-sheet-limits", path: "/dev/preview/LockdownSheet", query: refinedQuery("default"), devices: guestSocialDevices, explicit: true,
    steps: [{ click: '[data-testid="lockdown-limits"]', waitFor: ".lockdown-limits" }], measure: lockdownMeasure },
  { id: "lockdown-sheet-places", path: "/dev/preview/LockdownSheet", query: refinedQuery("settings"), devices: guestSocialDevices, explicit: true,
    steps: [lockdownPlaces], measure: lockdownMeasure },
  { id: "lockdown-sheet-confirmDelete", path: "/dev/preview/LockdownSheet", query: refinedQuery("settings"), devices: guestSocialDevices, explicit: true,
    steps: [lockdownPlaces, { click: 'role=radio[name="Delete"]' }, { click: '[data-testid="lockdown-confirm"]', waitFor: '[data-testid="lockdown-delete"]' }],
    measure: lockdownMeasure },
  { id: "lockdown-sheet-confirmOff", path: "/dev/preview/LockdownSheet", query: refinedQuery("off"), devices: guestSocialDevices, explicit: true,
    steps: [{ click: '[data-testid="lockdown-turn-off"]', waitFor: '[data-testid="lockdown-confirm"]' }], measure: lockdownMeasure },
  { id: "settings-privacy-lockdown", hash: "people", devices: guestSocialDevices, explicit: true, steps: [openSettings, settingsGroup("privacy")],
    measure: ['[data-testid="lockdown-setting"]'] },
);
// Backgrounds (29 Nov 2026; crop before upload 5 Dec 2026): ProfileBackgroundPicker.preview.ts
// variants; Apple `-SHProfileBackgroundPreview <variant>` in ProfileBackgroundsUITests, same names.
STATES.push(...["default", "publicEmpty", "preparing", "cropping", "repositioning", "checking", "explicit", "guidelines",
  "unavailable", "done", "compactEmpty", "compactDone"].map((variant) => ({
  id: `profile-background-picker-${variant}`, path: "/dev/preview/ProfileBackgroundPicker", query: variantQuery(variant),
  devices: guestSocialDevices, explicit: true,
  measure: [".profile-background-picker", ".pbp-preview", ".pbp-status", ".pbp-error", ".pbp-actions .button", ...cropEditorMeasure],
})));
STATES.push(...["default", "noPrivateName", "guest"].map((variant) => ({
  id: `profile-names-form-${variant}`, path: "/dev/preview/ProfileNamesForm", query: variantQuery(variant),
  devices: guestSocialDevices, explicit: true,
  measure: [".profile-names-form", ".local-profile-field input", ".local-profile-help", ".local-profile-actions .button", ...privateNameMeasure],
})));

// Interests (28 Nov 2026, docs/specs/interests.md): your own profile's chips, the picker with a
// synonym search, Lena's shared highlight, the Interests group in the People and Events filters,
// and the optional signup step. The native InterestsUITests take the same names in the app
// (`-SHOpenPerson lena`, `-SHSignupInterests`).
const interestMeasure = [".interest-chip-row", ".interest-chip", ".interest-chip.shared", ".interest-chips-note", ".interest-dot"];
const pickerMeasure = [".interest-picker", ".ip-count", ".ip-item", ".ip-visibility", ".ip-remove", ".ip-legend", ".ip-search input",
  ".ip-option", ".ip-option small", ".ip-categories button", ".ip-add-custom"];
const aboutTab = 'role=tab[name="About me"]';
STATES.push(
  { id: "interests-own-profile", path: "/profile", devices: guestSocialDevices, fresh: true,
    steps: [{ click: aboutTab }, { scroll: ".interest-chip-row" }], measure: interestMeasure },
  { id: "interests-picker-synonym", path: "/profile", devices: guestSocialDevices, fresh: true,
    steps: [{ click: aboutTab }, { click: 'role=button[name="Edit interests"]' }, { fill: 'role=searchbox[name="Search interests"]', value: "bouldering" },
      { scroll: ".ip-options" }], measure: pickerMeasure },
  // Profile picture likes, replies and history (docs/specs/profile-picture-history.md).
  // Apple: ProfilePictureHistoryUITests.
  { id: "profile-picture-viewer", path: "/people", query: { person: "christopher" }, devices: composerDevices, fresh: true,
    steps: [{ click: 'role=region[name="Profile details"] >> role=button[name="View profile picture"]', waitFor: ".ppc img[data-avatar-image]" },
      { click: 'role=button[name="Next picture"]', waitFor: '.ppc[data-index="1"]' }],
    measure: ["dialog.avatar-viewer", ".ppc .ppc-where", ".ppc .ppc-actions"] },
  { id: "picture-reply-composer", path: "/people", query: { person: "christopher" }, devices: composerDevices, fresh: true,
    steps: [{ click: 'role=region[name="Profile details"] >> role=button[name="View profile picture"]', waitFor: ".ppc" },
      { click: 'role=button[name="Reply to picture"]', waitFor: '[data-testid="picture-reply-draft"] img' }],
    measure: ['[data-testid="picture-reply-draft"]'] },
  { id: "own-past-picture", hash: "people", devices: composerDevices, fresh: true,
    steps: [{ click: 'role=button[name="Your profile"]' },
      { click: 'role=region[name="Profile details"] >> role=button[name="View profile picture"]', waitFor: ".ppc" },
      { click: 'role=button[name="Next picture"]', waitFor: '.ppc[data-index="1"]' }],
    measure: ["dialog.avatar-viewer", ".ppc .ppc-owner"] },
  { id: "interests-person-shared", path: "/people", query: { person: "lena" }, devices: guestSocialDevices, fresh: true,
    steps: [{ click: `.context-pane >> ${aboutTab}` }, { scroll: ".context-pane .interest-chip-row" }], measure: interestMeasure },
  { id: "interests-people-filter", hash: "people", devices: guestSocialDevices, fresh: true,
    steps: [{ click: 'role=button[name="Search and filter"]' }, { click: '.interest-filter label:has-text("Climbing")' }],
    measure: [".filter-panel", ".interest-filter legend", ".interest-options label > span", ".filter-count"] },
  { id: "interests-events-filter", hash: "events", devices: guestSocialDevices, fresh: true,
    steps: [{ click: 'role=button[name="Search and filter"]' }, { click: '.interest-filter label:has-text("Repair")' }],
    measure: [".filter-panel", ".interest-filter legend", ".interest-options label > span", ".filter-count"] },
  { id: "interests-signup-step", path: "/dev/preview/ProfileInterestsStep", query: { chrome: "0", variant: "demo" },
    devices: guestSocialDevices, measure: [".profile-interests-step", ".pps-progress", ".profile-interests-step h2", ".pps-lead", ...pickerMeasure] },
);

const protectionPreview = {
  path: "/dev/preview/AccountProtection", devices: composerDevices,
  measure: [".notify-ask", '[role="dialog"]', ".protect-option", ".recovery-key-text"],
};
const securityPreview = {
  path: "/dev/preview/SecuritySettings", query: { chrome: "0", variant: "demo" },
  devices: composerDevices, measure: [".protection-summary", '[role="dialog"]', '[role="dialog"] h2'],
};
STATES.push(
  { id: "account-login", path: "/dev/preview/AccountLoginPreview", query: { chrome: "0" },
    devices: composerDevices, measure: [".ag-card", ".ag-form", ".ag-form input"] },
  { id: "account-recover", path: "/dev/preview/AccountLoginPreview", query: { chrome: "0", variant: "recover" },
    devices: composerDevices, measure: [".ag-card", ".ag-form", ".ag-form input"] },
  { ...protectionPreview, id: "protect-card", query: { chrome: "0" } },
  { ...protectionPreview, id: "recovery-prompt-dialog", query: { chrome: "0", variant: "recoveryPrompt" } },
  { ...protectionPreview, id: "protect-dialog", query: { chrome: "0", variant: "dialog" } },
  { ...protectionPreview, id: "security-recovery-save", query: { chrome: "0", variant: "recoveryKey" } },
  { ...securityPreview, id: "security-password-mismatch", steps: [
    { click: 'role=button[name="Change password"]', waitFor: 'role=dialog[name="Change password"]' },
    { fill: '[role="dialog"] input[autocomplete="new-password"] >> nth=0', value: "correct horse battery" },
    { fill: '[role="dialog"] input[autocomplete="new-password"] >> nth=1', value: "correct horse batterz" },
    { click: '[role="dialog"] button[type="submit"]', waitFor: '[role="alert"]' },
  ] },
  { ...securityPreview, id: "security-passkey-rename", query: { chrome: "0", variant: "passkeys" }, steps: [
    { click: 'role=button[name="Rename passkey"]', waitFor: 'role=dialog[name="Rename passkey"]' },
  ] },
  { ...securityPreview, id: "security-passkey-remove", query: { chrome: "0", variant: "passkeys" }, steps: [
    { click: 'role=button[name="Remove passkey"]', waitFor: 'role=dialog[name="Remove passkey"]' },
  ] },
  { ...securityPreview, id: "security-backup-codes-save", steps: [
    { click: 'role=button[name="Generate backup codes"]', waitFor: 'role=dialog[name="Confirm it’s you"]' },
    { click: 'role=button[name=/^Send a code to /]' },
    { fill: 'role=textbox[name="Code from the email"]', value: "123456" },
    { click: 'role=button[name="Confirm"]', waitFor: 'role=dialog[name="Save your backup codes"]' },
  ] },
  { ...securityPreview, id: "security-authenticator-setup", steps: [
    { click: 'role=radio[name=/^Authenticator app/]', waitFor: 'role=img[name="Authenticator setup QR code"]' },
  ] },
  { ...securityPreview, id: "security-second-factor-off", steps: [
    { click: 'role=radio[name=/^Password only/]', waitFor: 'role=dialog[name="Turn off the second step?"]' },
  ] },
);

const designDevices = ["iphone", "ipad", "mac"];
STATES.push(
  { id: "design-foundations", path: "/design", devices: designDevices, explicit: true,
    measure: [".design-header", ".design-type", ".design-swatches", ".design-index"] },
  { id: "design-sheet", path: "/design", devices: ["iphone", "ipad"], explicit: true,
    steps: [{ click: 'role=button[name="Try report error"]', waitFor: 'role=dialog[name="Report post"]' }],
    measure: [".post-sheet", ".report-sheet-categories"] },
  { id: "design-sheet-error", path: "/design", devices: ["iphone", "ipad"], explicit: true,
    steps: [{ click: 'role=button[name="Try report error"]' },
            { click: 'role=button[name="Harassment"]', waitFor: ".report-sheet-error" }],
    measure: [".post-sheet", ".report-sheet-error"] },
);

const props = ["fontFamily", "fontSize", "fontWeight", "lineHeight", "color", "backgroundColor", "backgroundImage", "borderRadius", "borderTopWidth", "outlineStyle", "boxShadow", "padding", "opacity"];

async function main() {
  await mkdir(out, { recursive: true });
  const browser = await chromium.launch();
  const report = {};
  const skipped = [];
  try {
    for (const [device, size] of Object.entries(DEVICES)) {
      for (const scheme of ["light", "dark"]) {
        const context = await browser.newContext({
          viewport: { width: size.width, height: webHeight(size) },
          deviceScaleFactor: size.scale,
          colorScheme: scheme,
          reducedMotion: "reduce",
          hasTouch: device !== "mac",
          isMobile: device === "iphone",
        });
        await context.addInitScript((seed) => {
          try { Object.defineProperty(crypto, "randomUUID", { value: () => seed, configurable: true }); } catch {}
          // Every page starts from fresh demo data, except the one `followLink` opens (it keeps
          // the demo post the link was made for).
          try {
            if (sessionStorage.getItem("apple-reference-keep-storage") === "1") sessionStorage.removeItem("apple-reference-keep-storage");
            else localStorage.clear();
          } catch {}
        }, SEED);
        await context.addInitScript(() => {
          const phase = new URL(location.href).searchParams.get("summaryReference");
          if (location.pathname !== "/dev/preview/ChatFiles" || !phase) return;
          Object.defineProperty(globalThis, "Summarizer", {
            value: {
              availability: async () => "available",
              create: async () => {
                if (phase === "loading") await new Promise(() => {});
                return {
                  summarize: async () => {
                    if (phase === "generating") await new Promise(() => {});
                    return "An incomplete result…";
                  },
                  destroy: () => {},
                };
              },
            },
          });
        });
        if (only?.includes("chat-read-aloud-progress")) {
          await context.addInitScript(() => {
            if (!window.speechSynthesis) return;
            Object.defineProperty(SpeechSynthesisUtterance.prototype, "voice", { writable: true, configurable: true });
            window.speechSynthesis.getVoices = () => [{ localService: true, lang: "en-US" }];
            window.speechSynthesis.speak = (utterance) => {
              utterance.onboundary?.({ charIndex: "Bring the little lamp".length });
            };
          });
        }
        if (only?.some((id) => voiceStates.includes(id))) {
          await context.addInitScript(() => {
            navigator.mediaDevices.getUserMedia = async () => {
              const context = new AudioContext();
              const tone = context.createOscillator();
              const output = context.createMediaStreamDestination();
              tone.connect(output);
              tone.start();
              return output.stream;
            };
          });
        }
        const page = await context.newPage();
        if (size.insets) {
          const cdp = await context.newCDPSession(page);
          await cdp.send("Emulation.setSafeAreaInsetsOverride", { insets: { top: 0, ...size.insets } });
        }
        for (const state of STATES) {
          if (state.devices ? !state.devices.includes(device) : device === "mac" || device.endsWith("landscape")) continue;
          if (state.explicit && !only?.includes(state.id)) continue;
          if (only?.length && !only.includes(state.id)) continue;
          // One broken state (a selector the web no longer has) is reported and skipped, so the
          // rest of the reference is still written (the comparison is report-only).
          try {
          const url = new URL(base);
          url.searchParams.set("theme", scheme);
          url.searchParams.set("media", state.media ?? "full");
          if (state.path) url.pathname = state.path;
          for (const [key, value] of Object.entries(state.query ?? {})) url.searchParams.set(key, value);
          if (state.hash) url.hash = state.hash;
          // States that measure real motion turn reduced motion off for themselves.
          if (state.motion) await page.emulateMedia({ reducedMotion: "no-preference" });
          if (state.appleMaps) {
            await context.addInitScript(() => Object.defineProperty(navigator, "platform", { value: "MacIntel" }));
          }
          await page.goto(url.href);
          // States that leave shell state behind (open dialog, map mode) start from a reload.
          if (voiceStates.includes(state.id)) {
            await page.evaluate(() => new Promise((resolve, reject) => {
              const request = indexedDB.deleteDatabase("socialhub-voice-drafts");
              request.onsuccess = () => resolve();
              request.onerror = () => reject(request.error);
            }));
          }
          if (state.fresh) {
            await page.evaluate(() => new Promise((resolve, reject) => {
              const request = indexedDB.deleteDatabase("socialhub-ui-demo-posts");
              request.onsuccess = () => resolve();
              request.onerror = () => reject(request.error);
            }));
            await page.reload();
          }
          await page.waitForLoadState("networkidle").catch(() => {});
          if (state.forget?.length) {
            await page.evaluate((keys) => { for (const key of keys) localStorage.removeItem(key); }, state.forget);
          }
          // Keys the state needs in localStorage (kept through one reload despite the fresh start).
          if (state.seed) {
            await page.evaluate((seed) => {
              for (const [key, value] of Object.entries(seed)) localStorage.setItem(key, value);
              sessionStorage.setItem("apple-reference-keep-storage", "1");
            }, state.seed);
            await page.reload();
            await page.waitForLoadState("networkidle").catch(() => {});
          }
          if (state.prepare) await state.prepare(page);
          for (const target of [state.click ?? []].flat()) {
            await page.locator(target).first().click({ timeout: 8000 });
            await page.waitForTimeout(600);
          }
          if (state.voiceLock) {
            await recordHandsFree(page);
            await page.locator(".voice-pause").waitFor();
          }
          if (state.wheel) {
            const owner = await page.locator(state.wheel.owner).boundingBox();
            await page.mouse.move(owner.x + owner.width * 0.5, Math.min(size.height * 0.45, owner.y + owner.height * 0.5));
            await page.mouse.wheel(0, 72);
            await page.locator(state.wheel.button).waitFor({ state: "visible" });
          }
          // Let time pass without input (e.g. hidden bars coming back after scrolling stops).
          if (state.wait) await page.waitForTimeout(state.wait);
          if (state.edgeHover) {
            const mouseY = state.edgeHover === "bottom" ? webHeight(size) - 40 : 40;
            await page.mouse.move(size.width / 2, mouseY);
          }
          if (state.focusChrome) await page.keyboard.press("Tab");
          if (state.edgeHover || state.focusChrome) {
            await page.getByRole("navigation", { name: "Main navigation" }).waitFor();
          }
          // Form steps (fill, press, click); a state whose steps fail (e.g. place search
          // offline) is skipped with a warning instead of stopping the whole reference.
          let failed = false;
          for (const step of state.steps ?? []) {
            try {
              const target = page.locator(step.fill ?? step.press ?? step.upload ?? step.scroll ?? step.pinch ?? step.draw ?? step.wheel ?? step.top ?? step.followLink ?? step.doubleClick ?? step.click).first();
              if (step.fill) await target.fill(step.value);
              // Open the link a field shows in this tab (share links: the key rides in the fragment).
              else if (step.followLink) {
                const next = new URL(await target.inputValue());
                for (const [key, value] of new URL(page.url()).searchParams) next.searchParams.set(key, value);
                await page.evaluate(() => sessionStorage.setItem("apple-reference-keep-storage", "1"));
                await page.goto(next.href);
              }
              else if (step.top) await page.evaluate(() => window.scrollTo(0, 0));
              else if (step.draw) {
                const box = await target.boundingBox();
                const point = ([x, y]) => [box.x + box.width * x, box.y + box.height * y];
                await page.mouse.move(...point(step.from));
                await page.mouse.down();
                await page.mouse.move(...point(step.to), { steps: 12 });
                await page.mouse.up();
              }
              else if (step.wheel) {
                await target.hover();
                await page.mouse.wheel(0, step.deltaY);
              }
              else if (step.pinch) await target.dispatchEvent("wheel", { ctrlKey: true, deltaY: 60, bubbles: true, cancelable: true });
              else if (step.scroll) await target.evaluate((element) => element.scrollIntoView({ block: "center" }));
              else if (step.upload && step.postDocument) await target.setInputFiles(documentFiles[0]);
              else if (step.upload && step.documents) await target.setInputFiles([...documentFiles, svgFile]);
              else if (step.upload && step.chatVideo) {
                await page.evaluate(() => Reflect.deleteProperty(crypto, "randomUUID"));
                const buffer = await readFile(new URL("../tests/fixtures/video/h264.mp4", import.meta.url));
                await target.setInputFiles({ name: "clip.mp4", mimeType: "video/mp4", buffer });
              }
              else if (step.upload && step.generatedPost) await target.setInputFiles(await generatedPostPhoto(page));
              else if (step.upload) {
                const photo = await page.evaluate(() => {
                  const canvas = Object.assign(document.createElement("canvas"), { width: 480, height: 600 });
                  const context = canvas.getContext("2d");
                  context.fillStyle = "#167B80";
                  context.fillRect(0, 0, 480, 600);
                  context.fillStyle = "#D27B32";
                  context.beginPath();
                  context.arc(240, 260, 130, 0, Math.PI * 2);
                  context.fill();
                  return canvas.toDataURL("image/jpeg", 0.85).split(",")[1];
                });
                await target.setInputFiles({ name: "contact.jpg", mimeType: "image/jpeg", buffer: Buffer.from(photo, "base64") });
              }
              else if (step.press) await target.press(step.key);
              else if (step.doubleClick) await target.dblclick();
              else if (step.fraction !== undefined) {
                const box = await target.boundingBox();
                await target.click({ position: { x: box.width * step.fraction, y: box.height / 2 } });
              } else await target.click();
              if (step.waitFor) await page.locator(step.waitFor).first().waitFor();
              await page.waitForTimeout(step.wait ?? 600);
            } catch (error) {
              console.warn(`${device}-${scheme}-${state.id}: step ${JSON.stringify(step)} failed: ${error.message.split("\n")[0]}`);
              failed = true;
              break;
            }
          }
          if (failed) continue;
          if (state.id === "voice-paused" || state.id === "voice-locked") {
            await page.locator(".mic-hint").waitFor({ state: "hidden" });
          }
          if (state.drag) {
            // A slow pointer drag across the row, released partway (like the flow spec's drag).
            const box = await page.locator(state.drag.target).first().boundingBox();
            const startX = state.drag.dx > 0 ? box.x + 30 : box.x + box.width - 80;
            const y = box.y + box.height / 2;
            await page.mouse.move(startX, y);
            await page.mouse.down();
            for (let step = 1; step <= 14; step++) await page.mouse.move(startX + (state.drag.dx * step) / 14, y);
            await page.mouse.up();
            await page.waitForTimeout(600);
          }
          if (state.hold) {
            // A pointer drag held partway (not released), e.g. the scanner ↔ form transition.
            const box = await page.locator(state.hold.target).first().boundingBox();
            const x = box.x + box.width / 2, y = box.y + Math.min(30, box.height / 2);
            await page.mouse.move(x, y);
            await page.mouse.down();
            await page.mouse.move(x, y + state.hold.dy, { steps: 12 });
          }
          await page.evaluate(() => document.fonts.ready);
          await page.waitForTimeout(400);
          const name = `${device}-${scheme}-${state.id}`;
          await page.screenshot({ path: path.join(out, `${name}.png`) });
          report[name] = await page.evaluate(({ selectors, props }) => {
            const result = {};
            for (const selector of selectors) {
              const elements = [...document.querySelectorAll(selector)].slice(0, 3);
              result[selector] = elements.map((element) => {
                const rect = element.getBoundingClientRect();
                const style = getComputedStyle(element);
                return {
                  rect: { x: Math.round(rect.x * 10) / 10, y: Math.round(rect.y * 10) / 10, width: Math.round(rect.width * 10) / 10, height: Math.round(rect.height * 10) / 10 },
                  text: (element.textContent ?? "").trim().replace(/\s+/g, " ").slice(0, 60),
                  style: Object.fromEntries(props.map((prop) => [prop, style[prop]])),
                };
              });
            }
            return result;
          }, { selectors: state.measure, props });
          if (state.hold) await page.mouse.up();
          if (state.motion) await page.emulateMedia({ reducedMotion: "reduce" });
          } catch (error) {
            const name = `${device}-${scheme}-${state.id}`;
            skipped.push(name);
            console.warn(`Web reference: skipped ${name}: ${String(error?.message ?? error).split("\n")[0]}`);
            await page.mouse.up().catch(() => {});
            await page.emulateMedia({ reducedMotion: "reduce" }).catch(() => {});
          }
        }
        await context.close();
      }
    }
  } finally {
    await browser.close();
  }
  await writeFile(path.join(out, "geometry.json"), JSON.stringify(report, null, 1));
  console.log(`Web reference: ${Object.keys(report).length} screenshots and geometry in ${out}`);
  if (skipped.length) {
    console.warn(`Web reference: ${skipped.length} states skipped (see the lines above)`);
    if (process.env.SOCIALHUB_REFERENCE_STRICT === "1") process.exitCode = 1;
  }
}
// Detail screens keep the tab bar; phones show only the back button top left (29 Nov 2026;
// native DetailNavigationUITests, same state ids).
STATES.push(
  { id: "detail-event-tabbar", hash: "events", fresh: true, click: ".gathering",
    measure: [".context-pane .back", ".nav-position", ".bottom-nav a"] },
  { id: "detail-profile-tabbar", hash: "people", fresh: true, click: lena,
    devices: ["iphone", "ipad", "ipad-landscape", "mac"],
    measure: [".context-pane .back-wrap", ".nav-position", ".bottom-nav a"] },
);
// Sticker library (29 Nov 2026, docs/specs/stickers.md; native ChatsUITests/StickerPacksUITests,
// same state ids): the sticker tab with its pack bar and Manage button, Manage packs, New pack
// and the Telegram import page (demo build, empty library).
const stickerTab = [".chat-item", "[data-component=MessageComposer] .emoji", 'role=tab[name="Stickers"]'];
STATES.push(
  { id: "chat-stickers", hash: "chats", fresh: true, click: stickerTab,
    measure: [".emoji-panel", ".categories.packs .category", ".category.pack.manage", ".panel-heading", ".sticker-cell"] },
  { id: "sticker-packs", hash: "chats", fresh: true, click: [...stickerTab, 'role=button[name="Manage sticker packs"]'],
    measure: [".sticker-packs", ".sticker-packs-header h2", ".sticker-packs-actions .button", ".sticker-pack-row"] },
  { id: "sticker-packs-new", hash: "chats", fresh: true, click: [...stickerTab, 'role=button[name="Manage sticker packs"]', 'role=button[name="New pack"]'],
    measure: [".sticker-packs", ".sticker-packs-body input", ".sticker-packs-note", ".sticker-packs-body .button"] },
  { id: "sticker-packs-import", hash: "chats", fresh: true, click: [...stickerTab, 'role=button[name="Manage sticker packs"]', 'role=button[name="Import from Telegram"]'],
    measure: [".sticker-packs", ".sticker-import-form input", ".sticker-packs-note", ".sticker-import-form .button"] },
);
// The composer's shared place picker and photo editor (29 Nov 2026; tests/flows/posts-place.spec.ts,
// posts-photo-edit.spec.ts). Bare previews; the native PostPlaceUITests and ComposerPhotoEditUITests
// launch the same states with `-SHComposerPreview located|cityOnly|pickerPost|pickerPostEmpty|
// photoEditor|photoEditorEdited` and take the same names (the place picker inside the composer).
STATES.push(
  ...["located", "cityOnly"].map((variant) => ({
    id: `post-composer-${variant}`, path: "/dev/preview/PostComposer", query: { chrome: "0", variant },
    devices: guestSocialDevices, explicit: true, measure: [...composerStateMeasure, ".composer-location-chip", ".composer-location"],
  })),
  ...["post", "postEmpty"].map((variant) => ({
    id: `place-picker-${variant}`, path: "/dev/preview/PlacePicker", query: { chrome: "0", variant },
    devices: guestSocialDevices, explicit: true,
    measure: [".place-picker", ".place-picker-title", ".place-map", ".place-picker-chosen", ".place-picker-locate", ".place-add"],
  })),
  ...["default", "edited", "zoomed"].map((variant) => ({
    id: `photo-editor-${variant}`, path: "/dev/preview/PhotoEditor", query: variantQuery(variant),
    devices: guestSocialDevices, explicit: true,
    measure: [".photo-editor-bar", ".photo-editor-area", ".photo-editor-crop", ".photo-editor-tabs button", ".photo-editor-chips button",
      ".photo-editor-slider", ".photo-editor-icon", ".photo-editor-slider-icon"],
  })),
);
// Landscape (owner request, 5 Dec 2026; tests/flows/landscape.spec.ts, src/lib/landscape.css):
// every main screen with the phone on its side; native LandscapeUITests takes the same names
// (`iphone-landscape-light-landscape-people`, …). 874pt keeps one column like the web at 874px;
// the Pro Max (956pt) and iPad landscape open details side by side.
const landscapeDevices = ["iphone-landscape", "iphone-promax-landscape", "ipad-landscape"];
const landscapeShell = [".bottom-nav", ".add-fab", ".header-left .more-toggle", ".header-right .share", ".filter-fab"];
const landscapeLena = { click: lena, waitFor: "#context-pane .profile-header h1" };
const landscapeProfile = ["#context-pane", "#context-pane .profile-header", "#context-pane .profile-header h1", "#context-pane .portrait-wrap"];
STATES.push(
  ...["people", "posts", "events", "spaces", "chats"].map((section) => ({
    id: `landscape-${section}`, hash: section, fresh: true, devices: landscapeDevices, measure: landscapeShell,
  })),
  { id: "landscape-people-right", hash: "people", fresh: true, devices: landscapeDevices, measure: landscapeShell },
  { id: "landscape-people-map", hash: "people", fresh: true, devices: landscapeDevices,
    click: 'role=button[name="Show map"]', measure: [...landscapeShell, ".people-map"] },
  { id: "landscape-menu", hash: "people", fresh: true, devices: ["iphone-landscape", "iphone-promax-landscape"],
    click: ".header-left .more-toggle", measure: [".menu"] },
  { id: "landscape-settings-account", hash: "people", fresh: true, devices: ["iphone-landscape", "iphone-promax-landscape"],
    click: [".header-left .more-toggle", "role=button[name=/Account and profile/]"], measure: [".menu"] },
  { id: "landscape-profile", hash: "people", fresh: true, devices: landscapeDevices, steps: [landscapeLena], measure: landscapeProfile },
  ...[["about-me", "About me"], ["events", "Events"], ["projects", "Projects"]].map(([slug, tab]) => ({
    id: `landscape-profile-${slug}`, hash: "people", fresh: true, devices: landscapeDevices,
    steps: [landscapeLena, { click: `#context-pane [role="tab"][data-tab="${tab}"]` }], measure: landscapeProfile,
  })),
  { id: "landscape-own-profile", hash: "posts", fresh: true, devices: landscapeDevices,
    click: ".app-shell .my-profile", measure: [".profile-header", ".profile-header h1", ".portrait-wrap"] },
  { id: "landscape-share", hash: "posts", fresh: true, devices: landscapeDevices,
    click: 'role=button[name="Share your profile"]', measure: [".share-profile", ".share-profile .qr-card", ".share-profile h1", ".share-profile .back-link"] },
  { id: "landscape-event", hash: "events", fresh: true, devices: landscapeDevices, click: ".gathering",
    measure: ["#context-pane", ".context-pane .back", ".hero"] },
  { id: "landscape-space", hash: "spaces", fresh: true, devices: landscapeDevices, click: ".gathering",
    measure: ["#context-pane", ".context-pane .back", ".hero"] },
  { id: "landscape-chat", hash: "chats", fresh: true, devices: landscapeDevices, click: ".chat-item",
    measure: ["#context-pane", "[data-component=MessageComposer]"] },
  { id: "landscape-chat-pane-across-tabs", hash: "people", fresh: true,
    devices: ["iphone-promax-landscape", "ipad-landscape", "mac"],
    steps: [{ click: 'role=button[name="View Marco\'s profile"]' },
      { click: 'role=button[name="Message"]', waitFor: "#chat-messages" },
      { click: 'role=link[name="Posts"]', waitFor: '[data-section="posts"]' }],
    measure: ["#context-pane", "#chat-messages", "#main-content .post-composer"] },
  { id: "landscape-call", hash: "chats", fresh: true, devices: landscapeDevices,
    click: [".chat-item", "#context-pane >> role=button[name=/voice call/i]"], measure: [".call-screen", ".call-avatar", ".call-controls"] },
  { id: "landscape-post-composer", hash: "posts", fresh: true, devices: landscapeDevices,
    click: "#main-content .post-composer textarea", measure: composerMeasure },
  { id: "landscape-event-composer", hash: "events", fresh: true, devices: landscapeDevices, click: ".add-fab", measure: [".modal"] },
  { id: "landscape-add-contact", hash: "add_contact", fresh: true, devices: landscapeDevices, measure: [".scanner", ".camera-area"] },
  { id: "landscape-profile-picture", hash: "people", fresh: true, devices: landscapeDevices,
    steps: [landscapeLena, { click: "#context-pane .portrait-edit" }], measure: ["dialog.avatar-viewer", "dialog.avatar-viewer img[data-avatar-image]"] },
  { id: "landscape-profile-background", hash: "people", fresh: true, devices: landscapeDevices,
    steps: [landscapeLena, { click: "#context-pane .header-bg-edit" }], measure: ["dialog.avatar-viewer", "dialog.avatar-viewer img[data-avatar-image]"] },
  { id: "landscape-post-media", hash: "posts", fresh: true, devices: landscapeDevices,
    click: '[data-post-id="craft-night"] .media-button', measure: viewerMeasure },
);
// Run only when executed (compare-apple-screenshots.mjs imports DEVICES).
if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) await main();
