/**
 * Server and core error codes → short, friendly sentences. Core errors arrive as
 * "<status>: <code>" (for example "429: message_rate_limited").
 */
const FRIENDLY: Record<string, string> = {
  interest_check_unavailable: "Tags can’t be checked right now, so they can’t be added. Try again later.",
  interest_check_rate_limited: "You’ve tried a lot of tags in a short time. Try again in a while.",
  invalid_interest_tag: "Use 2–40 letters, numbers, spaces and & ' - + . # / only.",
  invalid_interest: "One of these interests isn’t available any more. Remove it and try again.",
  interest_check_required: "One of your public tags needs to be checked again: make it private, then public.",
  public_posting_paused: "You can’t add public tags while public posting is paused. Keep them private for now.",
  message_rate_limited: "You’re sending messages very fast. Try again in a moment.",
  connection_rate_limited: "You’ve sent a lot of connection requests today. Try again tomorrow.",
  daily_connection_limit: "You’ve made a lot of new connections today. Try again tomorrow.",
  qr_rate_limited: "Your QR code refreshed very often. Wait a moment, then try again.",
  registration_rate_limited: "Too many new devices from this network right now. Try again later.",
  rate_limited: "That was a lot at once. Try again in a moment.",
  message_too_large: "That message is too long to send.",
  account_required: "Create an account to send files.",
  username_taken: "That username is already taken.",
  invalid_username: "Use 3–40 lowercase letters, numbers or _, starting with a letter.",
  connection_code_used: "That QR code was already used. Ask them to show a fresh one.",
  already_connected: "You’re already connected.",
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
