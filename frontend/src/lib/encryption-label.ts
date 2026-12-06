/**
 * How a chat or call describes its encryption (owner, 6 Dec 2026; docs/reports/post-quantum.md §8
 * "Showing the state"). The flag comes from the shared core (`post_quantum` in the chat list,
 * derived from this device's MLS group: hybrid X25519 + ML-KEM-768 for every member), never from
 * a fixed string. A chat that is still classical (someone on an outdated app) says "End-to-end
 * encrypted" and upgrades by itself once everyone has updated. Apple: SocialHubKit
 * `EncryptionLabel` (same wording).
 */
export type EncryptedThing = "chat" | "call";

/** Short label: "Post-quantum end-to-end encrypted" or "End-to-end encrypted". */
export function encryptionLabel(postQuantum: boolean | undefined) {
  return postQuantum ? "Post-quantum end-to-end encrypted" : "End-to-end encrypted";
}

/** Lower-case form for use after "·" or inside a sentence. */
export function encryptionPhrase(postQuantum: boolean | undefined) {
  return postQuantum ? "post-quantum end-to-end encrypted" : "end-to-end encrypted";
}

/** "This chat is post-quantum end-to-end encrypted." / "This call is end-to-end encrypted." */
export function encryptionSentence(thing: EncryptedThing, postQuantum: boolean | undefined) {
  return `This ${thing} is ${encryptionPhrase(postQuantum)}.`;
}

/** Shown under a classical chat: it moves to the hybrid suite on its own. */
export const UPGRADE_HINT = "It becomes post-quantum end-to-end encrypted automatically once everyone in it has updated the app.";
