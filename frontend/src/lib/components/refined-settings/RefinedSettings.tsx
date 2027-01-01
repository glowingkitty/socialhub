/**
 * What is in the refined design's settings (docs/specs/settings-design.md "The refined design"):
 * every group and its page, built from the shared settings rows. `RefinedSettingsMenu` lays them
 * out. Only shown behind the design switch; today's settings stay in AppShell until then.
 */
import SummaryModelSettings from "./SummaryModelSettings";
import { sectionHref } from "#lib/navigation";
import { demo, ui, notify, resetDemo } from "#lib/demo";
import { appearance, appearanceOptions } from "#lib/appearance";
import { ownPublic, ownShownCity } from "#lib/public-directory";
import AppearanceSettings from "./AppearanceSettings";
import LockdownSetting from "../LockdownSetting";
import { t, tRich } from "#lib/i18n";
import { demoSettings, populationOptions, setNearbyPeople, setProfileCards } from "#lib/demo-settings";
import CallRelaySetting from "./CallRelaySetting";
import { LEGAL_DOCS, LEGAL_TITLE, legalHref } from "#lib/legal/LegalDocument";
import { learnMoreHref, openLearnMore } from "#lib/learn-more";
import RemovalRequestForm from "./RemovalRequestForm";
import { REMOVAL_REQUEST_PATH } from "#lib/report-reasons";
import { allowNotifications, setReplyDelay } from "#lib/chat-reminders";
import { replySettings } from "#lib/reply-reminders";
import { pushState, pushSupport } from "#lib/web-push";
import { pushTest, sendTestNotification } from "#lib/push-test";
import { NotificationDeviceRows, ReplyReminderRow, reminderStatusNote } from "./ReminderSettings";
import CatchUpSettings from "./CatchUpReminderSetting";
import NotificationTypeSettings, { notificationTypesNote } from "./NotificationTypeSettings";
import { notificationSwitches, setNotificationSwitch } from "#lib/notification-settings";
import { ChatPhotoProtectionSetting } from "./ChatPhotoProtectionSetting";
import { BirthdayReminderSetting } from "./BirthdayReminderSetting";
import CalendarSetting from "./CalendarSetting";
import { prefersAppleMaps } from "#lib/chat-place";
import { BlockedPeople, EmailNotificationSettings, RejectedRequests } from "./ConnectionSettings";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsInfoRow, SettingsLinkRow, SettingsNotice, SettingsRow, SettingsSection, SettingsValueRow, SettingsSheetRow } from "../SettingsRow";
import MessageRequestSettings, { DeclinedMessageRequests } from "./MessageRequestSettings";
import ReadReceiptSettings from "./ReadReceiptSettings";
import LastSeenSettings from "./LastSeenSettings";
import CheckinSettings from "./CheckinSettings";
import PublicAudioSetting from "./PublicAudioSetting";
import ContactDiscoverySettings from "./ContactDiscoverySettings";
import SecuritySettings from "./SecuritySettings";
import ProfileLinkSettings from "./ProfileLinkSettings";
import { SettingsSubpage } from "../SettingsMenu";
import ReportProblem, { DiagnosticSettings } from "./Diagnostics";
import { sendDiagnosticReport } from "#lib/diagnostics/submit";
import StorageAndData from "./StorageAndData";
import ChatHistorySettings from "./ChatHistorySettings";
import BufferSettings from "./BufferSettings";
import ModerationStatus from "../ModerationStatus";
import { PlansPage } from "../PlansSettings";
import { openAccountSheet } from "#lib/backend/account-sheet";
import { friendlyError } from "#lib/backend/errors";
import { backend, REAL_BACKEND } from "#lib/backend";
import { mediaOff, PROOF_GALLERY } from "#lib/media";
import type { useGuestAccount } from "#lib/backend/guest";
import { usePage } from "#lib/router";
import RefinedSettingsMenu from "../RefinedSettingsMenu";
import type { LegalDoc } from "#lib/legal/LegalDocument";

export interface RefinedSettingsProps {
  /** Signed in with an account. */
  signedIn: boolean;
  guestAccount: ReturnType<typeof useGuestAccount>;
  avatar?: string;
  /** A group page to open at once (a deep link). */
  initialOpen: string | null;
  /** Open Account → Moderation status at once. */
  moderation: boolean;
  onModerationShown: () => void;
  onClose: () => void;
  onSearch: () => void;
  onProfile: () => void;
  onPalette: (id: string) => void;
  onLegal: (doc: LegalDoc) => void;
  onPrivacyDialog: (dialog: "export" | "delete") => void;
}

/** A username shown with its @ (data, not UI text). */
const atHandle = (handle: string) => (handle.startsWith("@") ? handle : "@" + handle);

export default function RefinedSettings({ signedIn, guestAccount, avatar, initialOpen, moderation, onModerationShown, onClose, onSearch, onProfile, onPalette: palette, onLegal: setLegalDoc, onPrivacyDialog: setPrivacyDialog }: RefinedSettingsProps) {
  const page = usePage();
  // What everyone sees; nothing while an account's public profile isn't known yet.
  const shownCity = signedIn && REAL_BACKEND ? ownShownCity() : demo.me.homeCity;
  const shownIn = shownCity || (signedIn && REAL_BACKEND && !ownPublic.loaded ? undefined : t("settings.psNone"));
  const callRelay = <CallRelaySetting onChange={(value) => void import("#lib/calls/real").then(({ setAlwaysRelay }) => setAlwaysRelay(value))} />;
  const notificationMode: "demo" | "account" | "guest" = !REAL_BACKEND ? "demo" : backend().reminders?.available() ? "account" : "guest";
  const reminderProps = {
    delayMinutes: replySettings.delayMinutes,
    support: pushSupport(),
    permission: pushState.permission,
    mode: notificationMode,
    subscribed: pushState.subscribed,
    onDelay: (minutes: number | null) => void setReplyDelay(minutes).catch((error: Error) => notify(friendlyError(error, t("settings.reminderSaveFailed")))),
    onAllow: () => void allowNotifications(),
    test: pushTest.view,
    onTest: () => {
      pushTest.view = { state: "sending" };
      void sendTestNotification().then((view) => { pushTest.view = view; });
    },
  };
  return <RefinedSettingsMenu className="sc-appshell menu" initialOpen={moderation ? "account" : initialOpen} onClose={onClose}
    me={{ name: demo.me.name, handle: demo.me.handle ? atHandle(demo.me.handle) : "", avatar, onOpen: () => { onClose(); onProfile(); } }}
    groups={[
    // The only way to the explainer from inside the app, guests included (docs/specs/learn-more.md).
    { id: "learn-more", label: t("settings.moreAbout"), onSelect: () => { onClose(); openLearnMore(); } },
    { id: "report-problem", label: t("settings.reportProblem"), content: <ReportProblem send={sendDiagnosticReport} /> },
    {
      id: "account", label: t("settings.refinedAccount"),
      value: signedIn && demo.me.handle ? (demo.me.handle.startsWith("@") ? demo.me.handle : `@${demo.me.handle}`) : undefined,
      content: <SettingsSubpage initial={moderation} onShown={onModerationShown}>{(moderationOpen, setModeration) => moderationOpen
        ? <div className="sc-appshell moderation-page" role="group" aria-label={t("settings.moderationStatus")} data-settings-subpage="moderation">
          <button type="button" className="sc-appshell menu-item" onClick={() => setModeration(false)}>{t("settings.backToAccount")}</button>
          <h3 className="sc-appshell">{t("settings.moderationStatus")}</h3>
          <ModerationStatus onNavigate={() => { onClose(); }} />
        </div> : <>
        <SettingsSection icon="person" title={t("settings.psProfile")} testId="account-profile">
          {guestAccount ? <SettingsRow icon={<SettingsGlyph name="signOut" />} label={t("settings.logIn")} testId="menu-log-in"
            onClick={() => { onClose(); guestAccount("login"); }} /> : null}
          <SettingsRow icon={<SettingsGlyph name="edit" />} label={t("settings.editProfile")} testId="menu-edit-profile"
            onClick={() => { onClose(); onProfile(); }} />
          {/* The username lives here; the profile is edited in place (owner request, 5 Dec 2026). */}
          {signedIn && demo.me.handle ? <SettingsInfoRow icon={<SettingsGlyph name="person" />} testId="settings-username"
            label={atHandle(demo.me.handle)} detail={t("settings.psUsernameDetail")} /> : null}
        </SettingsSection>
        {signedIn || (!guestAccount && backend().posts.moderation) ? <SettingsSection icon="key" title={t("settings.psAccountSection")} testId="account-account">
          {signedIn ? <SettingsRow icon={<SettingsGlyph name="device" />} label={t("settings.accountSyncLogout")} testId="account-sheet"
            onClick={() => { onClose(); openAccountSheet(); }} /> : null}
          {/* Strikes are private: only here, never on posts, the profile or the composer. */}
          {!guestAccount && backend().posts.moderation ? <SettingsRow icon={<SettingsGlyph name="flag" />} label={t("settings.moderationStatus")}
            testId="moderation-status" onClick={() => setModeration(true)} /> : null}
        </SettingsSection> : null}
      </>}</SettingsSubpage>,
    },
    // Billing (docs/specs/subscriptions.md "Payments"): accounts only. The id stays
    // `plan`: Stripe's return URLs open `?settings=plan`.
    ...(backend().billing ? [{
      id: "plan", label: t("settings.refinedPlan"),
      content: (back: () => void) => <PlansPage overview={{ onBack: back, onGuest: onClose }} />,
    }] : []),
    {
      id: "privacy", label: t("settings.refinedPrivacy"),
      content: <SettingsSubpage>{(diagnostics, setDiagnostics) => diagnostics ? <>
        <button type="button" className="sc-appshell menu-item" onClick={() => setDiagnostics(false)}>{t("settings.refinedPrivacy")}</button>
        <h3>{t("settings.diagnostics")}</h3>
        <DiagnosticSettings />
      </> : <>
        {/* Owner, 23 Dec 2026: one line per setting, grouped by what people look for; the long
            explanations sit behind "More about these settings" in each section. */}
        <LockdownSetting />
        <SettingsSection icon="chat" title={t("settings.psReach")} testId="privacy-reach" more={[
          { label: t("settings.psMessageRequests"), text: t("requests.mrAllowNote") },
          { label: t("settings.psHideFromPeople"), text: t("requests.mrHideNote") },
          { label: t("profile.linkSettingsTitle"), text: t("profile.linkSettingsNote") },
          ...(signedIn ? [{ label: t("settings.psFindMe"), text: t("privacy.contactDiscoveryNote") }] : []),
        ]}>
          <MessageRequestSettings />
            <SettingsSheetRow icon={<SettingsGlyph name="call" />} label={t("settings.refinedCalls")} value={t("settings.refinedCallsMet")} testId="calls-row">
              {() => <><p>{t("settings.refinedCallsNote")}</p><p>{t("calls.relayNote")}</p><div className="settings-rows" data-grouped="">{callRelay}</div></>}
            </SettingsSheetRow>
            <BlockedPeople />
          <ProfileLinkSettings />
          {signedIn ? <ContactDiscoverySettings /> : null}
        </SettingsSection>
        <SettingsSection icon="eye" title={t("settings.psSeen")} testId="privacy-seen" more={[
          { label: t("settings.psReadReceipts"), text: t("privacy.readReceiptsHelp") },
          { label: t("settings.psLastActive"), text: t("privacy.lastSeenHelp") },
          { label: t("settings.psCheckins"), text: t("settings.checkinsEnabledHint") },
        ]}>
          <LastSeenSettings />
          <ReadReceiptSettings />
          <SettingsRow icon={<SettingsGlyph name="here" />} label={t("settings.refinedShownIn")} value={shownIn} testId="shown-in"
            onClick={() => { onClose(); onProfile(); }} />
          {signedIn || !REAL_BACKEND ? <CheckinSettings /> : null}
          <PublicAudioSetting />
        </SettingsSection>
        <SettingsSection icon="shield" title={t("settings.refinedMore")} testId="privacy-calls" more={[
          { label: t("settings.psBlockNudes"), text: t("chats.strangerPhotoNote") },
        ]}>
          <ChatPhotoProtectionSetting />
        </SettingsSection>
        <SettingsSection icon="block" title={t("settings.psBlocked")} testId="privacy-blocked">
          <RejectedRequests />
          <DeclinedMessageRequests />
        </SettingsSection>
        <SettingsSection icon="lock" title={t("settings.psAccount")} testId="privacy-account">
          {signedIn ? <SettingsRow icon={<SettingsGlyph name="key" />} label={t("settings.psPasskeys")}
            onClick={() => { onClose(); openAccountSheet(); }} /> : null}
          <SettingsRow icon={<SettingsGlyph name="pulse" />} label={t("settings.diagnostics")} testId="settings-diagnostics"
            onClick={() => setDiagnostics(true)} />
        </SettingsSection>
        <p className="settings-footnote">{t("settings.encryptedNote")}</p>
      </>}</SettingsSubpage>,
    },
    {
      id: "security", label: t("settings.groupSecurity"),
      content: <SecuritySettings security={backend().security} />,
    },
    {
      id: "notifications", label: t("settings.refinedNotifications"),
      value: pushState.permission !== "denied" && Object.values(notificationSwitches.value).some(Boolean) ? t("common.on") : t("common.off"),
      content: <>
              {/* Owner, 23 Dec 2026: one line per setting; long notes behind "More about these settings". */}
              {pushState.permission === "denied" ? (
    <SettingsNotice tone="warning"><span data-notification-help>{t("settings.psNotificationsBlocked")}</span></SettingsNotice>
              ) : null}
              <SettingsSection icon="bell" title={t("notifications.typesHeading")} testId="notifications-types" more={[
    { label: t("settings.psWhereTheyArrive"), text: notificationTypesNote(notificationMode) },
    { label: t("notifications.typeCalls"), text: t("settings.callsNotificationNote") },
              ]}>
    <NotificationTypeSettings
      switches={notificationSwitches.value}
      mode={notificationMode}
      error={notificationSwitches.error}
      onChange={(id, on) => void setNotificationSwitch(id, on)}
    />
              </SettingsSection>
              <SettingsSection icon="clock" title={t("settings.psReminders")} testId="notifications-reminders" more={[
    { label: t("notifications.replyRemindersLabel"), text: reminderStatusNote(reminderProps) },
    { label: t("notifications.catchUpTitle"), text: t("notifications.catchUpNote") },
    { label: t("notifications.birthdayRemindersTitle"), text: t("notifications.birthdayRemindersNote") },
    { label: t("settings.psCalendar"), text: t("events.calendarSettingNoteWeb") },
              ]}>
    <ReplyReminderRow {...reminderProps} />
    <CatchUpSettings />
    <BirthdayReminderSetting />
    <CalendarSetting />
              </SettingsSection>
              <EmailNotificationSettings section />
              <SettingsSection icon="send" title={t("settings.psThisDevice")} testId="notifications-device">
    <NotificationDeviceRows {...reminderProps} />
              </SettingsSection>
      </>,
    },
    {
      // Cross-posting public posts through the account's Buffer (docs/specs/crossposting.md).
      id: "connected", label: t("settings.refinedCrossPosting"),
      content: <BufferSettings account={signedIn} />,
    },
    {
      id: "appearance", label: t("settings.groupAppearance"),
      value: t(appearanceOptions.find((option) => option.value === appearance.preference)?.labelKey ?? "settings.appearanceSystem"),
      content: <>
              <AppearanceSettings palette={ui.palette} onPalette={palette} cards={demoSettings.profileCards}
    onCards={setProfileCards} mapsApp={prefersAppleMaps()} />
      </>,
    },
    { id: "ai", label: t("settings.groupAi"), content: <SummaryModelSettings /> },
    {
      // Auto-download and what this browser keeps (docs/specs/media-sync.md).
      id: "storage", label: t("settings.refinedStorage"),
      content: <StorageAndData />,
    },
    {
      // Chat history backups, restores and new devices (docs/specs/chat-history.md).
      id: "backups", label: t("settings.backups"),
      content: <ChatHistorySettings history={backend().history} />,
    },
    {
      id: "data", label: t("settings.refinedData"),
      content: <>
        <SettingsSection icon="export" title={t("settings.psYourData")} testId="data-export">
          <SettingsRow icon={<SettingsGlyph name="export" />} label={t("settings.exportMyData")} detail={t("settings.psExportDetail")} testId="menu-export-data"
            onClick={() => { onClose(); setPrivacyDialog("export"); }} />
        </SettingsSection>
        <SettingsSection icon="contacts" title={t("settings.psContacts")} testId="data-contacts">
          <SettingsLinkRow icon={<SettingsGlyph name="plus" />} label={t("settings.addContact")} testId="menu-add-contact"
            href={sectionHref("add_contact", { palette: ui.palette, url: page.url, preservePanel: false })}
            onClick={() => { onClose(); }} />
          {!REAL_BACKEND ? <SettingsLinkRow icon={<SettingsGlyph name="reset" />} label={t("settings.contactRecovery")} testId="menu-contact-recovery"
            href={sectionHref("add_contact", { url: page.url, preservePanel: false, query: { recover: "contacts" } })}
            onClick={() => { onClose(); }} /> : null}
        </SettingsSection>
      </>,
    },
    {
      id: "legal", label: t("settings.groupLegal"),
      content: <SettingsSection icon="doc" title={t("settings.psDocuments")} testId="legal-documents">
        {LEGAL_DOCS.map((doc) => <SettingsLinkRow key={doc} icon={<SettingsGlyph name="doc" />} label={LEGAL_TITLE[doc]} href={legalHref(doc)}
          testId={`menu-legal-${doc}`} onClick={(event) => { event.preventDefault(); setLegalDoc(doc); }} />)}
      </SettingsSection>,
    },
    {
      // DSA Art. 16 notice form, also public at /removal-request (no account needed).
      id: "removal", label: t("settings.refinedRemoval"),
      content: <>
        <RemovalRequestForm submit={(request) => backend().removalRequest(request)} />
        <p className="settings-footnote">{tRich("settings.removalNote", { address: `${location.host}${REMOVAL_REQUEST_PATH}`, link: (c) => <a href={REMOVAL_REQUEST_PATH}>{c}</a> })}</p>
      </>,
    },
    {
      id: "about", label: t("settings.groupAbout"),
      content: <>
        <p className="settings-footnote">{t("settings.aboutText")}</p>
        <p className="settings-footnote"><a href={learnMoreHref()} onClick={(event) => { event.preventDefault(); onClose(); openLearnMore(); }}>{t("settings.learnMoreLink")}</a></p>
        <SettingsSection icon="grid" title={t("settings.psDemoTools")} testId="about-tools">
          {!REAL_BACKEND ? <SettingsValueRow icon={<SettingsGlyph name="group" />} label={t("settings.samplePopulation")} testId="sample-population"
            value={String(demoSettings.nearbyPeople)} onChange={(value) => setNearbyPeople(value)}
            options={populationOptions.map((count) => ({ value: String(count), label: t("settings.populationCount", { count }), icon: <SettingsGlyph name="group" /> }))} /> : null}
          <SettingsRow icon={<SettingsGlyph name="search" />} label={t("shell.searchThisSection")} trailing="none" testId="search-this-section"
            onClick={() => { onSearch(); onClose(); }} />
          <SettingsLinkRow icon={<SettingsGlyph name="grid" />} label={t("settings.artboardExplorer")} href="/dev/artboards" external testId="artboard-explorer" />
          <SettingsLinkRow icon={<SettingsGlyph name="palette" />} label={t("settings.componentLibrary")} href={`/dev/preview?palette=${ui.palette}`} external testId="component-library" />
          {/* The recorded walkthroughs show the demo photos, so they go with them (media-off mode). */}
          {PROOF_GALLERY && !mediaOff ? <SettingsLinkRow icon={<SettingsGlyph name="play" />} label={t("settings.watchWalkthroughs")} href={PROOF_GALLERY} external testId="watch-walkthroughs" /> : null}
        </SettingsSection>
        {!REAL_BACKEND ? <SettingsSection icon="reset" title={t("settings.psDemoData")} testId="about-demo">
          <SettingsRow icon={<SettingsGlyph name="reset" />} label={t("settings.resetDemo")} detail={t("settings.psResetDetail")} trailing="none" testId="reset-demo"
            onClick={() => { void resetDemo().then(() => { onClose(); }, () => notify(t("settings.resetFailed"))); }} />
        </SettingsSection> : null}
      </>,
    },
    { id: "delete", label: t("settings.groupDelete"), danger: true, onSelect: () => { onClose(); setPrivacyDialog("delete"); } },
    ]} />;
}
