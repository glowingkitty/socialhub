/**
 * Server and core error codes → short, friendly sentences. Core errors arrive as
 * "<status>: <code>" (for example "429: message_rate_limited"). The sentences are `errors.*`
 * messages, the same keys as the Apple app (`CoreErrors` in CoreBridge.swift).
 */
import { t, type MessageKey, type MessageParams } from "#lib/i18n";

/** A message key without placeholders (can be passed to `t()` from data). */
export type PlainMessageKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

const FRIENDLY: Record<string, PlainMessageKey> = {
  // Group chats (docs/specs/group-chats.md); before the generic "rate_limited".
  community_cloud_acknowledgment_required: "groups.communityReviewCloudWarning",
  community_cloud_unavailable: "groups.communityReviewUnavailable",
  community_cloud_daily_cap: "groups.communityReviewCloudLimit",
  community_cloud_monthly_cap: "groups.communityReviewCloudLimit",
  community_cloud_rate_limited: "groups.communityReviewCloudLimit",
  community_cloud_blocked: "groups.communityReviewBlocked",
  community_cloud_not_cleared: "groups.communityReviewBlocked",
  community_media_wait: "groups.communityReviewWait",
  community_media_limit: "groups.communityReviewMediaLimit",
  group_name_not_allowed: "errors.groupNameNotAllowed",
  group_name_check_unavailable: "errors.groupNameCheckUnavailable",
  invalid_group_name: "errors.invalidGroupName",
  group_rate_limited: "errors.groupRateLimited",
  group_check_rate_limited: "errors.groupCheckRateLimited",
  too_many_members: "errors.tooManyMembers",
  group_full: "errors.groupFull",
  admin_required: "errors.adminRequired",
  creator_stays_admin: "errors.creatorStaysAdmin",
  peer_key_package_pending: "errors.peerKeyPackagePending",
  in_person_connection_required: "errors.inPersonConnectionRequired",
  pending_outbox_requires_retry: "errors.pendingOutboxRequiresRetry",
  device_enrollment_pending: "errors.deviceEnrollmentPending",
  interest_check_unavailable: "errors.interestCheckUnavailable",
  interest_check_rate_limited: "errors.interestCheckRateLimited",
  invalid_interest_tag: "errors.invalidInterestTag",
  invalid_interest: "errors.invalidInterest",
  interest_check_required: "errors.interestCheckRequired",
  public_posting_paused: "errors.publicPostingPaused",
  // About me on the own profile: the public text and links (docs/specs/private-profile.md).
  about_guidelines: "errors.aboutGuidelines",
  about_check_unavailable: "errors.aboutCheckUnavailable",
  invalid_public_about: "errors.invalidPublicAbout",
  invalid_public_link: "errors.invalidPublicLink",
  too_many_public_links: "errors.tooManyPublicLinks",
  // About me story (lib/about-story.ts).
  story_item_not_public: "errors.storyItemNotPublic",
  too_many_story_items: "errors.tooManyStoryItems",
  invalid_story_answer: "errors.invalidStoryAnswer",
  unknown_story_prompt: "errors.unknownStoryPrompt",
  invalid_story: "errors.invalidStory",
  document_too_large: "errors.documentTooLarge",
  private_profile_too_large: "errors.privateProfileTooLarge",
  // Ways to reach you, as the core checks them (contact_model::validate_account).
  invalid_account: "errors.invalidAccount",
  unsafe_account_href: "errors.unsafeAccountHref",
  too_many_accounts: "errors.tooManyAccounts",
  profile_rate_limited: "errors.profileRateLimited",
  invalid_accounts: "errors.invalidAccounts",
  invalid_phone: "errors.invalidPhone",
  invalid_email: "errors.invalidEmail",
  message_rate_limited: "errors.messageRateLimited",
  community_message_limit: "errors.messageRateLimited",
  connection_rate_limited: "errors.connectionRateLimited",
  daily_connection_limit: "errors.dailyConnectionLimit",
  qr_rate_limited: "errors.qrRateLimited",
  registration_rate_limited: "errors.registrationRateLimited",
  guest_daily_call_limit: "errors.guestDailyCallLimit",
  rate_limited: "errors.rateLimited",
  // Scheduled posts (owner, 23 Dec 2026): say what is full and what helps.
  scheduled_day_full: "schedule.dayFullError",
  scheduled_too_fast: "schedule.tooFast",
  scheduled_waiting_full: "schedule.waitingFull",
  message_too_large: "errors.messageTooLarge",
  account_required: "errors.accountRequired",
  email_delivery_unavailable: "errors.emailDeliveryUnavailable",
  username_taken: "errors.usernameTaken",
  invalid_username: "errors.invalidUsername",
  own_connection_code: "errors.ownConnectionCode",
  connection_code_expired: "errors.connectionCodeExpired",
  connection_code_used: "errors.connectionCodeUsed",
  qr_clock_skew: "errors.qrClockSkew",
  already_connected: "errors.alreadyConnected",
  // Pairing by typed code works only with up-to-date devices (post-quantum pairing keys).
  call_needs_update: "errors.callNeedsUpdate",
  pairing_needs_link: "errors.pairingNeedsLink",
  profile_required: "errors.profileRequired",
  transport_failed: "errors.transportFailed",
  // Paid plans (billing).
  billing_unavailable: "settings.plansUnavailable",
  billing_provider_error: "errors.billingProvider",
  payment_overdue: "errors.billingOverdue",
  already_subscribed: "errors.billingAlready",
  subscribed_in_app: "errors.subscribedInApp",
  plan_required: "errors.planRequired",
  quota_storage: "errors.quotaStorage",
  quota_profile_checks: "errors.quotaProfileChecks",
};

export function errorCode(error: unknown): string {
  const raw = error instanceof Error ? error.message : String(error);
  return raw.replace(/^\d{3}:\s*/, "").trim();
}

export function friendlyError(error: unknown, fallback = t("errors.fallback")): string {
  const code = errorCode(error);
  // How far ahead the plan lets events start (402 plan_horizon, with its days when the core passes them).
  if (code.includes("plan_horizon")) return t("errors.planHorizon", { days: horizonDays(error) ?? 92 });
  for (const [key, text] of Object.entries(FRIENDLY)) if (code.includes(key)) return t(text);
  return fallback;
}

/** Sign-up and log-in wording (Apple `CoreErrors.account`); unknown codes are shown as they are. */
const ACCOUNT_ERRORS: Record<string, PlainMessageKey> = {
  "invalid_verification": "errors.invalidVerification",
  wrong_password: "errors.wrongPassword",
  too_many_attempts: "errors.tooManyAttempts",
  passkey_unavailable: "errors.passkeyUnavailable",
  passkey_cancelled: "errors.passkeyCancelled",
  passkey_prf_unavailable: "errors.passkeyPrfUnavailable",
  passkey_setup_incomplete: "errors.passkeySetupIncomplete",
  passkey_unknown: "errors.passkeyUnknown",
  passkey_verification_failed: "errors.passkeyVerificationFailed",
  password_too_short: "errors.passwordTooShort",
  password_too_common: "onboarding.passwordStrengthCommon",
  password_too_long: "errors.passwordTooLong",
  invalid_migration_code: "errors.invalidMigrationCode",
  invalid_credentials: "errors.invalidCredentials",
  invalid_authenticator_code: "errors.invalidAuthenticatorCode",
  login_expired: "errors.loginExpired",
  no_recovery_key: "errors.recoveryFailed",
  account_not_found: "errors.recoveryFailed",
  invalid_recovery_key: "errors.invalidRecoveryKey",
  wrong_recovery_key: "errors.invalidRecoveryKey",
  invalid_backup_code: "errors.invalidBackupCode",
  invalid_reset_challenge: "errors.resetExpired",
  no_recovery_passkey: "errors.noRecoveryPasskey",
  email_already_registered: "errors.emailAlreadyRegistered",
  guest_data_requires_signup: "errors.guestDataRequiresSignup",
  username_taken: "errors.usernameTakenPickAnother",
  invalid_username: "errors.invalidUsername",
  signup_full: "errors.signupFull",
  signup_email_not_allowed: "errors.signupEmailNotAllowed",
  signup_email_domain_not_allowed: "errors.signupEmailDomainNotAllowed",
  email_delivery_unavailable: "errors.emailDeliveryUnavailable",
  transport_failed: "errors.serverUnreachable",
  locked_elsewhere: "errors.lockedElsewhere",
};
export function accountErrorMessage(error: unknown) {
  const raw = error instanceof Error ? error.message : String(error);
  for (const [code, key] of Object.entries(ACCOUNT_ERRORS)) if (raw.includes(code)) return t(key);
  return raw;
}

/** The days a 402 `plan_horizon` names, when the error text carries them. */
export function horizonDays(error: unknown): number | null {
  const match = /"?days"?\s*[:=]\s*(\d+)/.exec(error instanceof Error ? error.message : String(error));
  return match ? Number(match[1]) : null;
}
