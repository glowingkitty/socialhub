/**
 * Server and core error codes → short, friendly sentences. Core errors arrive as
 * "<status>: <code>" (for example "429: message_rate_limited").
 */
const FRIENDLY: Record<string, string> = {
  // Group chats (docs/specs/group-chats.md); before the generic "rate_limited".
  group_name_not_allowed: "That group name breaks the community guidelines. Try another one.",
  group_name_check_unavailable: "Group names can’t be checked right now. Try again in a few minutes.",
  invalid_group_name: "Give the group a name of up to 60 characters.",
  group_rate_limited: "You’ve created a lot of groups today. Try again tomorrow.",
  group_check_rate_limited: "You’ve tried a lot of group names in a short time. Try again in a while.",
  too_many_members: "A group can have up to 20 members.",
  group_full: "Group is full (20/20).",
  admin_required: "Only group admins can do that.",
  creator_stays_admin: "The person who created the group stays an admin.",
  peer_key_package_pending: "Someone you chose hasn’t opened SocialHub on any device yet. Try again later.",
  in_person_connection_required: "You can only add people you’ve met in person.",
  pending_outbox_requires_retry: "A previous change is still being sent. Try again in a moment.",
  device_enrollment_pending: "This device is still being added to this chat. It happens by itself when the other person or another of your devices opens SocialHub; then send again.",
  interest_check_unavailable: "Tags can’t be checked right now, so they can’t be added. Try again later.",
  interest_check_rate_limited: "You’ve tried a lot of tags in a short time. Try again in a while.",
  invalid_interest_tag: "Use 2–40 letters, numbers, spaces and & ' - + . # / only.",
  invalid_interest: "One of these interests isn’t available any more. Remove it and try again.",
  interest_check_required: "One of your public tags needs to be checked again: make it private, then public.",
  public_posting_paused: "You can’t add public tags while public posting is paused. Keep them private for now.",
  // About me on the own profile: the public text and links (docs/specs/private-profile.md).
  about_guidelines: "This text can’t be public: it breaks the community guidelines. Change it or keep it for people you’ve met.",
  about_check_unavailable: "Public text can’t be checked right now, so it wasn’t saved. Try again later.",
  invalid_public_about: "Keep the public text to 500 characters.",
  invalid_public_link: "That link can’t be shown publicly. Use an https:// link.",
  too_many_public_links: "You can show up to 8 ways to reach you publicly.",
  // About me story (lib/about-story.ts).
  story_item_not_public: "Only your public projects and public posts can be shown to everyone. Choose People you’ve met for this one.",
  too_many_story_items: "Your story can have up to 12 items.",
  invalid_story_answer: "Write an answer of up to 250 characters.",
  unknown_story_prompt: "That prompt isn’t available any more. Pick another one.",
  invalid_story: "That story item can’t be saved. Remove it and add it again.",
  document_too_large: "Documents can be up to 10 MB.",
  private_profile_too_large: "That’s too much text for your profile. Shorten it a little.",
  // Ways to reach you, as the core checks them (contact_model::validate_account).
  invalid_account: "That way to reach you can’t be saved. Check the username, number or link.",
  unsafe_account_href: "That link can’t be saved. Use a link that starts with https://.",
  too_many_accounts: "You can save up to 50 ways to reach you.",
  profile_rate_limited: "You’ve changed your profile a lot in a short time. Wait a minute, then try again.",
  invalid_accounts: "Your ways to reach you can’t be saved. Remove the last one and try again.",
  invalid_phone: "Type a phone number, e.g. +49 151 2345678.",
  invalid_email: "Type an email address, e.g. name@example.org.",
  message_rate_limited: "You’re sending messages very fast. Try again in a moment.",
  connection_rate_limited: "You’ve sent a lot of connection requests today. Try again tomorrow.",
  daily_connection_limit: "You’ve made a lot of new connections today. Try again tomorrow.",
  qr_rate_limited: "Your QR code refreshed very often. Wait a moment, then try again.",
  registration_rate_limited: "Too many new devices from this network right now. Try again later.",
  guest_daily_call_limit: "This guest account has reached its daily call limit. Try again tomorrow or create a free account.",
  rate_limited: "That was a lot at once. Try again in a moment.",
  message_too_large: "That message is too long to send.",
  account_required: "Create a free account to send photos and files.",
  username_taken: "That username is already taken.",
  invalid_username: "Use 3–40 lowercase letters, numbers or _, starting with a letter.",
  own_connection_code: "This is your own connection code. Show it to someone else to connect.",
  connection_code_expired: "That QR code expired. Ask them to show a fresh one.",
  connection_code_used: "That QR code was already used. Ask them to show a fresh one.",
  already_connected: "You’re already connected.",
  // Pairing by typed code works only with up-to-date devices (post-quantum pairing keys).
  call_needs_update: "Calls need everyone in this chat on the current app version. Ask them to update, then try again.",
  pairing_needs_link: "That device needs an update first, or open its pairing link or QR code instead of typing the code.",
  profile_required: "Choose a username first.",
  transport_failed: "The server can’t be reached. Check your connection.",
};

export function errorCode(error: unknown): string {
  const raw = error instanceof Error ? error.message : String(error);
  return raw.replace(/^\d{3}:\s*/, "").trim();
}

export function friendlyError(error: unknown, fallback = "Something went wrong. Try again."): string {
  const code = errorCode(error);
  for (const [key, text] of Object.entries(FRIENDLY)) if (code.includes(key)) return text;
  return fallback;
}
