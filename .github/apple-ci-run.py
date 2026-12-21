"""Run all configured Apple destinations in one GitHub-hosted macOS job."""
import json
import os
import shutil
from pathlib import Path
import subprocess
import sys


TAB_NAVIGATION_UI_TESTS = {
    "SocialHubUITests": [
        "ChatsUITests/testReselectingChatsReturnsToTheConversationList",
        "ChatsUITests/testTabSwitchRestoresOpenChatScrollAndDraft",
        "DetailNavigationUITests/testReselectingPeopleEventsAndSpacesReturnsToTheirLists",
        "DetailNavigationUITests/testReselectingPostsClosesThePostThenScrollsToTop",
        "DetailNavigationUITests/testReselectingMapTabsRestoresTheDefaultView",
    ],
    "SocialHubMacUITests": [
        "WideShellControlsUITests/testReselectingTabClosesItsPaneAndPreservesTheBorrowedChat",
    ],
}


BILLING_PHONE_TESTS = [
    "PlansUITests/testTheBillingPageShowsUsageTiersAndPurchases",
    "UpgradeSheetUITests/testTheWelcomeNoteShowsOnce",
]
BILLING_PHONE_MODELS = {
    "iphone-mini": "iPhone 13 mini",
    "iphone-promax": "iPhone 17 Pro Max",
}


# Run right after the build, before the long checks: the shared bottom sheet (every sheet and filter)
# and the Events search that must stay open (phone and tablet).
SHEET_UI_TESTS = {
    "SocialHubUITests": [
        "BottomSheetUITests/testFiltersUseTheSharedSheet",
        "BottomSheetUITests/testComposerSheetsUseTheSharedSheet",
        "BottomSheetUITests/testEventSearchOpensAndStaysOpen",
    ],
}


# The call flow (cancel, leave a voice message, record, send) runs as its own small job.
CALL_UI_TESTS = {
    "SocialHubUITests": [
        "CallLeaveMessageUITests/testCancelLeaveAVoiceMessageRecordAndSend",
        "CallLeaveMessageUITests/testADeclinedCallClosesAtOnceAndOffersItInTheChat",
        "CallLeaveMessageUITests/testAnUnansweredVoiceCallOffersAVoiceMessageAfterFiveSeconds",
    ],
}


EARLY_UI_TESTS = {
    "SocialHubUITests": [
        "ChatsUITests/testNotificationTapOpensExactChatOnColdLaunch",
        "ChatsUITests/testNotificationTapOpensExactChatWhenAppIsAlreadyRunning",
        "ChatsUITests/testNotificationTapClosesAnOpenSheet",
        "ChatsUITests/testNotificationTapLeavesAnotherChatAndRepeatsOnTheSameChat",
        "LongChatUITests/testOpeningTenThousandMixedMessages",
        "LongChatUITests/testOpeningAtAnOlderUnreadMessageShowsTheDivider",
        "LongChatUITests/testPrependingKeepsTheVisibleMessageInPlace",
        "LongChatUITests/testReadAloudContinuesAcrossAnEntirePageOfSkippedMessages",
        "LongChatUITests/testSendingInALongChatKeepsTheNewestMessagesVisible",
        "LongChatUITests/testTheKeyboardOpeningTypingAndClosingKeepsTheNewestMessagesVisible",
        "LongChatUITests/testLongPressingAMessageWithTheKeyboardOpenShowsReplyAndKeepsTheDraft",
        "LongChatUITests/testOpeningAChatWhoseLastMessageIsYourVoiceMessageShowsIt",
        "LongChatUITests/testOpeningAGroupWhoseLastMessageIsYourVoiceMessageShowsIt",
        "LongChatUITests/testATranscriptArrivingAfterOpeningKeepsTheVoiceMessageInView",
        "LongChatUITests/testSendingWhileScrolledUpBringsTheNewestMessagesBack",
        "LongChatUITests/testSendingAVoiceMessageInALongChatKeepsTheNewestMessagesVisible",
        "LongChatUITests/testSendingAnImageInALongChatKeepsTheNewestMessagesVisible",
        "ContactInviteUITests/testImportedContactCopiesInviteFromMessenger",
        "ContactInviteUITests/testContactInviteConsentAndConnectedStates",
        "ImageCropGestureUITests/testDoubleTapAndDragMoveTheImageInsideTheFixedFrame",
        "ImageCropGestureUITests/testPinchInsideProfileSheetChangesZoomWithoutMovingTheStage",
        "PostComposerUITests/testOpeningPostsFromChatsRendersTheComposerToolbar",
        "ChatMessageMenuUITests/testHeartTogglesAndTheMenuCanBeDismissedRepeatedly",
        "ChatMessageMenuUITests/testMessageMenuActionsAndSelection",
        "ComposerSurfaceUITests/testChatAndPostFieldSurfacesInLightAndDark",
        "ComposerSurfaceUITests/testChatLocationOpensAndSharesFromTheBottomSheet",
        "ComposerSurfaceUITests/testSendRemainsTappableWithSchedulingTipVisible",
        "ComposerSurfaceUITests/testPostDefaultsToTheLastSelectedAudience",
        "ComposerSurfaceUITests/testChatAndPostOpenTheSystemAttachmentMenu",
        "PostComposerUITests/testRecordPostAudioAndPlayFromTheFeed",
        "PostComposerUITests/testSharedPostControlsAndScheduleSheet",
        "CommunityReviewUITests/testCommunityReviewDisclosureAndSave",
        "ProfileSectionsUITests/testContentPagingAndSwitcherScrub",
        "ProfileUITests/testConnectedProfileCentersMessage",
        "ViewControlsPlacementUITests/testPostsViewControlsSitAtTheBottomLeft",
        "ViewControlsPlacementUITests/testFullScreenPostOptionsSitTopRightLikeTheCloseButton",
        "DetailNavigationUITests/testEdgeSwipeBackFromAProfileToItsSection",
        "ChatsUITests/testComposerDocksToTheSoftwareKeyboard",
        "CrosspostUITests/testOwnPostDetailsShowsAccountPlatformOpenAndUnfinishedDelivery",
        "LoginFormUITests/testProfileImageOpensLoginAndBackKeepsDraft",
        "ChatFilesUITests/testPDFCardAndViewer",
        "EventsUITests/testEventOpensJoinsAndReturns",
        "EventsUITests/testSpaceSavedToggle",
        "EventsUITests/testCoLocatedEventsOpenInChronologicalOrderFromMap",
        "CommunityCreationUITests/testCommunitySearchScrollAndDismissWithKeyboardOpen",
        "EventsUITests/testAddEvent",
        "ShareSheetUITests/testLinkToChatWithMessage",
        "ShareSheetUITests/testVoiceMessageFromTheShareSheet",
        "ShareSheetUITests/testPhotoToNewPost",
        "ShareSheetUITests/testEventLinkOpensPrefilledEvent",
        "ShareSheetUITests/testFilePreviewAndMultipleRecipients",
        "ShareSheetUITests/testCompactPostAndSubscriptionMessage",
        "ShareSheetUITests/testCompactEventUsesMetadataAndDatePickers",
        "ContactShortcutsUITests/testContactLinkOpensTheProfile",
        "ContactShortcutsUITests/testMessageLinkOpensTheChat",
        "ContactShortcutsUITests/testCallLinksAndUnknownContactsDoNothing",
        "ContactShortcutsUITests/testSpotlightActivationOpensTheExactSocialHubProfile",
        "ContactShortcutsUITests/testSpotlightActivationOpensTheExactImportedProfile",
        "ContactShortcutsUITests/testPrivacySettingExplainsIndexedContactDetails",
        "EventsUITests/testAddSpaceLocationAndInterestsStartEmptyAndCompact",
        "EventsUITests/testSignedOutCreationShowsAccountPrompt",
        "AddContactUITests/testPeopleAddButtonOpensTheScannerWithTheNoCameraState",
        "GuestSocialUITests/testVoiceRecordingIsLockedForGuests",
        "GuestSocialUITests/testAttachButtonOpensSignupForGuests",
        "ProfileImagesUITests/testSignupPhotoStepsPrivateThenPublic",
        "ProfileLinksUITests/testTheOwnerSeesTwoActionsAndMetNeedsTheCode",
        "SecuritySettingsUITests/testChangePasswordChecksBothFields",
        "TranscriptionUITests/testReceivedVoiceMessageWithoutTranscriptIsTranscribedAutomatically",
        "TranscriptionUITests/testTouchMessageMenuEnablesNativeSelectionForOneMessage",
        "TranscriptionUITests/testTouchMessageMenuEnablesNativeSelectionForOneTranscript",
        "ChatMediaUITests/testMessageActionsReplyPinAndScreenshot",
    ],
    "SocialHubMacUITests": [
        "LongChatUITests/testOpeningTenThousandMixedMessages",
        "LongChatUITests/testOpeningAtAnOlderUnreadMessageShowsTheDivider",
        "ContactInviteUITests/testImportedContactCopiesInviteFromMessenger",
        "ContactInviteUITests/testContactInviteConsentAndConnectedStates",
        "ImageCropGestureUITests/testDoubleTapAndDragMoveTheImageInsideTheFixedFrame",
        "SpotlightSettingsUITests/testSpotlightSettingOnMac",
        "ChatPDFUITests/testPDFPreviewOpensAndPages",
        "ChatMessageMenuUITests/testHeartTogglesAndTheMenuCanBeDismissedRepeatedly",
        "ChatMessageMenuUITests/testMessageMenuActionsAndSelection",
        "ComposerSurfaceUITests/testChatAndPostFieldSurfacesInLightAndDark",
        "ComposerSurfaceUITests/testChatLocationOpensAndSharesFromTheBottomSheet",
        "ComposerSurfaceUITests/testSendRemainsTappableWithSchedulingTipVisible",
        "ComposerSurfaceUITests/testPostDefaultsToTheLastSelectedAudience",
        "CommunityReviewUITests/testCommunityReviewDisclosureAndSave",
        "ProfileSheetLoginUITests/testProfileImageOpensLoginAndBackKeepsDraft",
        "WideShellControlsUITests/testMouseHoldAndDragSelectTranscriptWithoutMessageMenu",
        "AddContactUITests/testPeoplePlusOpensTheContactSheetDirectly",
    ],
}


def destination_ids():
    inventory = json.loads(subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "-j"], text=True
    ))
    result = {}
    for runtime, sims in inventory["devices"].items():
        platform, _, version = runtime.rsplit(".", 1)[-1].partition("-")
        sort_version = tuple(map(int, version.split("-"))) if version else ()
        for sim in sims:
            if sim["isAvailable"]:
                result.setdefault((platform, sim["name"]), []).append((sort_version, sim["udid"]))
    return {key: max(value)[1] for key, value in result.items()}


def run(argv):
    return subprocess.run(argv, check=False).returncode


def run_tests(common, derived, selection, output, settings):
    return run([*common, "-derivedDataPath", derived, "test-without-building", *selection,
                "-resultBundlePath", str(output), "-parallel-testing-enabled", "NO",
                "-test-timeouts-enabled", "YES", "-maximum-test-execution-time-allowance", "300", *settings])


def check_billing_phones(common, derived, target, settings, sims, output):
    failures = []
    destination = common.index("-destination") + 1
    selection = [f"-only-testing:{target}/{test}" for test in BILLING_PHONE_TESTS]
    for name, model in BILLING_PHONE_MODELS.items():
        udid = sims.get(("iOS", model))
        if not udid:
            created = subprocess.run(
                ["xcrun", "simctl", "create", model, model], capture_output=True, text=True
            )
            if created.returncode:
                print(created.stderr.strip(), file=sys.stderr)
                failures.append(f"{name}: required simulator unavailable ({model})")
                continue
            udid = created.stdout.strip()
        command = common.copy()
        command[destination] = f"platform=iOS Simulator,id={udid}"
        print(f"{name}: running the launch gift and Billing checks on {model}", flush=True)
        if run_tests(command, derived, selection, output / f"{name}-billing.xcresult", settings):
            failures.append(f"{name}: Billing UI checks")
    return failures


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("RUNNER_OS") != "macOS":
        raise SystemExit("Apple app tests require the GitHub-hosted macOS lane.")
    mode = os.environ["APPLE_CI_MODE"]
    devices = json.loads(os.environ["APPLE_CI_DEVICES"])
    if mode == "apple-ui":
        # Complete early checks on iPhone, iPad and Mac before building destinations
        # without an early check. Keep the configured order within each group.
        devices.sort(key=lambda device: not EARLY_UI_TESTS.get(device.get("ui")))
    package = os.environ.get("APPLE_CI_UNIT_PACKAGE")
    output = Path(os.environ["RUNNER_TEMP"]) / "apple-results"
    output.mkdir()
    failures = []
    builds = {}
    suites = []
    other_early_checks = []
    additional_billing_phones = None
    release_launch = None
    if mode in {"apple-unit", "apple-ui"} and package and run(["swift", "test", "--package-path", package]):
        failures.append("Swift package unit tests")
    if mode == "apple-ui":
        os.environ["SOCIALHUB_CHAT_BENCH_JOURNAL"] = str(Path(os.environ["RUNNER_TEMP"]) / "long-chat-journal.json")
        for check in ("testIndexedPage", "testFullProjection"):
            if run(["swift", "test", "--package-path", "apple/CoreSmoke", "--filter", f"ChatPageBenchmarkTests/{check}"]):
                failures.append(f"offline encrypted chat {check}")
    sims = destination_ids()
    for device in devices:
        name, scheme, dest = (device[key] for key in ("name", "scheme", "destination"))
        platform = dest.split(",")[0]
        key = (scheme, platform)
        target = device.get("unit" if mode == "apple-unit" else "ui")
        if (mode == "apple-ui" and not target) or (key in builds and (mode == "apple-build" or not target)):
            continue
        udid = None
        if platform.endswith(" Simulator"):
            model = dest.split("name=", 1)[1]
            udid = sims.get((platform.removeprefix("platform=").removesuffix(" Simulator"), model))
            if not udid:
                failures.append(f"{name}: required simulator unavailable ({model})")
                continue
            dest = f"{platform},id={udid}"
        common = ["xcodebuild", "-scheme", scheme, "-destination", dest]
        if device.get("project"):
            common.extend(("-project", device["project"]))
        settings = device.get("settings", ["CODE_SIGNING_ALLOWED=NO"])
        if mode == "apple-ui" and name == "iphone" and target:
            # Check the reported launch, Posts, and message-menu paths in the optimized app.
            release_launch = [*common, "-configuration", "Release", "-derivedDataPath", str(output / "iphone-release"),
                              "test", f"-only-testing:{target}/ShellUITests/testColdLaunchReachesTheAppShell",
                              f"-only-testing:{target}/PostComposerUITests/testOpeningPostsFromChatsRendersTheComposerToolbar",
                              f"-only-testing:{target}/ChatMessageMenuUITests/testHeartTogglesAndTheMenuCanBeDismissedRepeatedly",
                              "-resultBundlePath", str(output / "iphone-release-launch.xcresult"),
                              "-parallel-testing-enabled", "NO", *settings]
        if key not in builds:
            derived = str(output / f"{name}-products")
            if run([*common, "-derivedDataPath", derived, "build-for-testing", *settings]):
                failures.append(f"{name}: build")
                builds[key] = None
                continue
            builds[key] = derived
        derived = builds[key]
        if target and derived and mode != "apple-build":
            selection = [f"-only-testing:{target}"]
            if mode == "apple-ui":
                sheets = [f"{target}/{case}" for case in SHEET_UI_TESTS.get(target, [])]
                if sheets:
                    print(f"{name}: running the shared bottom sheet checks", flush=True)
                    if run_tests(common, derived, [f"-only-testing:{case}" for case in sheets],
                                 output / f"{name}-sheets.xcresult", settings):
                        failures.append(f"{name}: shared bottom sheet UI checks")
                    selection.extend(f"-skip-testing:{case}" for case in sheets)
                calls = [f"{target}/{case}" for case in CALL_UI_TESTS.get(target, [])]
                if calls:
                    print(f"{name}: running the call flow checks", flush=True)
                    if run_tests(common, derived, [f"-only-testing:{case}" for case in calls],
                                 output / f"{name}-calls.xcresult", settings):
                        failures.append(f"{name}: call flow UI checks")
                    selection.extend(f"-skip-testing:{case}" for case in calls)
                billing = {
                    "SocialHubUITests": BILLING_PHONE_TESTS,
                    "SocialHubMacUITests": ["BillingMacUITests/testGiftAndBillingInBothAppearances"],
                }.get(target, [])
                if billing:
                    cases = [f"{target}/{case}" for case in billing]
                    print(f"{name}: running the launch gift and Billing checks", flush=True)
                    if run_tests(common, derived, [f"-only-testing:{case}" for case in cases],
                                 output / f"{name}-billing.xcresult", settings):
                        failures.append(f"{name}: Billing UI checks")
                    selection.extend(f"-skip-testing:{case}" for case in cases)
                    if name == "iphone":
                        additional_billing_phones = (common, derived, target, settings)
                tab_checks = [f"{target}/{case}" for case in TAB_NAVIGATION_UI_TESTS.get(target, [])]
                if tab_checks:
                    print(f"{name}: running tab navigation checks", flush=True)
                    if run_tests(common, derived, [f"-only-testing:{case}" for case in tab_checks],
                                 output / f"{name}-tab-navigation.xcresult", settings):
                        failures.append(f"{name}: tab navigation UI checks")
                    selection.extend(f"-skip-testing:{case}" for case in tab_checks)
            early = [f"{target}/{case}" for case in EARLY_UI_TESTS.get(target, [])] if mode == "apple-ui" else []
            if early:
                profile_checks = [case for case in early if case in (
                    "SocialHubUITests/ProfileSectionsUITests/testContentPagingAndSwitcherScrub",
                    "SocialHubUITests/DetailNavigationUITests/testEdgeSwipeBackFromAProfileToItsSection",
                )]
                if udid and profile_checks:
                    # Read the trace while the simulator is still running.
                    run(["xcrun", "simctl", "bootstatus", udid, "-b"])
                    print(f"{name}: running profile paging checks", flush=True)
                    if run_tests(common, derived, [f"-only-testing:{case}" for case in profile_checks],
                                 output / f"{name}-profile-paging.xcresult", settings):
                        failures.append(f"{name}: profile paging UI checks")
                    run(["xcrun", "simctl", "spawn", udid, "log", "show", "--last", "15m",
                         "--style", "compact", "--predicate",
                         'subsystem == "dev.socialhub.app" AND category == "profile-pan"'])
                    run(["xcrun", "simctl", "shutdown", udid])
                chat_checks = [case for case in early if case.startswith(f"{target}/LongChatUITests/")]
                if chat_checks:
                    print(f"{name}: checking long-chat opening and history navigation", flush=True)
                    if run_tests(common, derived, [f"-only-testing:{case}" for case in chat_checks],
                                 output / f"{name}-chat-opening.xcresult", settings):
                        failures.append(f"{name}: long-chat UI checks")
                remaining = [case for case in early if case not in chat_checks and case not in profile_checks]
                if remaining:
                    other_early_checks.append((name, common, derived, remaining, settings))
                selection.extend(f"-skip-testing:{case}" for case in early)
            suites.append((name, common, derived, target, selection, settings))
    if additional_billing_phones:
        failures.extend(check_billing_phones(*additional_billing_phones, sims, output))
    # Run desktop early checks before the remaining simulator checks.
    other_early_checks.sort(key=lambda check: check[0] != "macos")
    for name, common, derived, cases, settings in other_early_checks:
        print(f"{name}: running {', '.join(cases)}", flush=True)
        if run_tests(common, derived, [f"-only-testing:{case}" for case in cases],
                     output / f"{name}-early-ui.xcresult", settings):
            failures.append(f"{name}: early UI checks")
    if release_launch and run(release_launch):
        failures.append("iphone: Release launch, Posts and message menu")
    for name, common, derived, target, selection, settings in suites:
        if run_tests(common, derived, selection, output / f"{name}.xcresult", settings):
            failures.append(f"{name}: {target}")
    if not builds:
        failures.append("No Apple app build ran")
    export_proof(output, Path(os.environ["RUNNER_TEMP"]) / "apple-proof")
    if failures:
        print("\n".join(failures), file=sys.stderr)
    return bool(failures)


def export_proof(results: Path, target: Path) -> None:
    """Copies the screenshots that UI tests attach as `proof-<name>` out of the result bundles, so
    the workflow can keep them (lock screen notifications and Live Activities have no web proof)."""
    target.mkdir(exist_ok=True)
    for bundle in sorted(results.glob("*.xcresult")):
        raw = target / ".raw" / bundle.stem
        if subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(bundle),
                           "--output-path", str(raw)], check=False).returncode:
            continue
        try:
            manifest = json.loads((raw / "manifest.json").read_text())
        except (OSError, ValueError):
            continue
        for test in manifest:
            for item in test.get("attachments", []):
                name = item.get("suggestedHumanReadableName", "")
                if name.startswith("proof-"):
                    shutil.copy(raw / item["exportedFileName"], target / f"{bundle.stem}-{name}")
    shutil.rmtree(target / ".raw", ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
