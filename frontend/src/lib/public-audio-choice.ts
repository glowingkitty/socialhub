/**
 * The one-time "public audio" decision (docs/specs/posting.md "Audio clips"): the first post for
 * Everyone with an audio clip asks whether to post the audio or only its transcript. The answer
 * is kept per account in the encrypted preferences (synced to the account's devices), with a
 * local copy for a fast start and for the demo. Settings → Privacy can reset it.
 * Native: PublicAudioChoice in SocialHubKit.
 */
import { backend } from "#lib/backend";

export type PublicAudioChoice = "audio" | "transcript";
export const PUBLIC_AUDIO_PREFERENCE = "public_post_audio";

const key = (account: string | null | undefined) => `socialhub.public-post-audio.${account ?? "local"}`;

export function parsePublicAudioChoice(value: unknown): PublicAudioChoice | null {
  return value === "audio" || value === "transcript" ? value : null;
}

export function localPublicAudioChoice(account: string | null | undefined): PublicAudioChoice | null {
  try { return parsePublicAudioChoice(localStorage.getItem(key(account))); } catch { return null; }
}

/** Fired on window when the decision changes in this tab. */
export const PUBLIC_AUDIO_CHANGED = "socialhub:public-audio-choice";

function cache(account: string | null | undefined, choice: PublicAudioChoice | null) {
  try {
    if (choice) localStorage.setItem(key(account), choice);
    else localStorage.removeItem(key(account));
  } catch { /* Optional local copy. */ }
  // An open composer follows a change made in Settings (or the other way round) at once.
  if (typeof window !== "undefined") {
    window.dispatchEvent(new CustomEvent(PUBLIC_AUDIO_CHANGED, { detail: { account: account ?? null, choice } }));
  }
}

/** The account's decision: the synced preference when there is one, else the local copy. */
export async function loadPublicAudioChoice(account: string | null | undefined): Promise<PublicAudioChoice | null> {
  const local = localPublicAudioChoice(account);
  if (!account) return local;
  const settings = await backend().preferences?.get().catch(() => null);
  if (!settings || !(PUBLIC_AUDIO_PREFERENCE in settings)) return local;
  const synced = parsePublicAudioChoice(settings[PUBLIC_AUDIO_PREFERENCE]);
  cache(account, synced);
  return synced;
}

/** Remember (or with null, forget) the decision locally and for the account's other devices. */
export async function savePublicAudioChoice(account: string | null | undefined, choice: PublicAudioChoice | null) {
  cache(account, choice);
  if (account) await backend().preferences?.set(PUBLIC_AUDIO_PREFERENCE, choice);
}
