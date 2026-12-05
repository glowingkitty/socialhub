/**
 * Call transcription consent (docs/specs/voice-transcription.md "D. Calls"): the pure rules every
 * device in a call applies to the same `transcribe` signals, so all of them agree on whether the
 * call is being transcribed.
 *
 * - Someone turns it on (`request`, a new section id). Everyone else must allow it; it starts only
 *   once every participant has allowed (the requester counts as allowed). One decline ends the run.
 * - The requester's device transcribes, locally. Nothing but these small signals leaves a device.
 * - Anyone can stop it (`stop`): it stops at once, and what was transcribed so far is kept as a
 *   section. Turning it on again asks everyone again (a new section).
 * - Someone who joins mid-call hasn't allowed: an active run pauses until they do.
 *
 * The status is derived, never sent: from the participants, who allowed, and whether the run was
 * active at some point. Apple: `CallTranscribe` in SocialHubKit (same rules, same test vectors:
 * `frontend/tests/unit/call-transcribe.vectors.json`).
 */

export type TranscribeStatus = "off" | "asking" | "asked" | "active" | "paused";

export interface Transcribe {
  status: TranscribeStatus;
  /** The run's section id (null when off). */
  section: string | null;
  /** The participant whose device transcribes (who turned it on). */
  requester: string | null;
  /** Everyone in the call, this device included (participant ids). */
  participants: string[];
  /** Who allowed the current run (the requester always). */
  allowed: string[];
  /** The current run was active at some point: stopping it keeps a section. */
  recorded: boolean;
  /** Finished sections in this call. */
  sections: number;
  /** Why the last run ended (shown until the next one starts). */
  notice: { kind: "declined" | "stopped" | "left"; by: string } | null;
}

export type TranscribeEvent =
  | { type: "request"; by: string; section: string }
  | { type: "allow"; by: string; section: string }
  | { type: "decline"; by: string; section: string }
  | { type: "stop"; by: string; section: string }
  /** The transcribing device's own view (for a device that missed the request). */
  | { type: "active" | "paused"; by: string; section: string }
  | { type: "join"; participant: string }
  | { type: "leave"; participant: string };

export interface TranscribeStep {
  state: Transcribe;
  /** A section that ended with this event (its run had been active): the transcriber keeps it. */
  ended: string | null;
}

export function transcribeIdle(participants: string[]): Transcribe {
  return { status: "off", section: null, requester: null, participants: [...new Set(participants)], allowed: [], recorded: false, sections: 0, notice: null };
}

/** The status of a run from who is in the call and who allowed it. */
function derive(t: Omit<Transcribe, "status">, me: string): TranscribeStatus {
  if (!t.section) return "off";
  if (t.participants.every((p) => t.allowed.includes(p))) return "active";
  if (t.recorded) return "paused";
  return t.allowed.includes(me) ? "asking" : "asked";
}
function settle(t: Omit<Transcribe, "status">, me: string): Transcribe {
  const status = derive(t, me);
  return { ...t, status, recorded: t.recorded || status === "active" };
}
function end(t: Transcribe, notice: Transcribe["notice"]): TranscribeStep {
  const ended = t.recorded ? t.section : null;
  return {
    state: { ...t, status: "off", section: null, requester: null, allowed: [], recorded: false, sections: t.sections + (ended ? 1 : 0), notice },
    ended,
  };
}

/** Apply one event as seen by participant `me`. Events for another section are ignored. */
export function transcribeStep(t: Transcribe, event: TranscribeEvent, me: string): TranscribeStep {
  const same = (section: string) => t.section !== null && section === t.section;
  switch (event.type) {
    case "request":
    case "active":
    case "paused":
      // One run at a time; a repeated request (sent again for someone who joined) changes nothing.
      if (t.section !== null || !t.participants.includes(event.by)) return { state: t, ended: null };
      return { state: settle({ ...t, section: event.section, requester: event.by, allowed: [event.by], recorded: false, notice: null }, me), ended: null };
    case "allow":
      if (!same(event.section) || !t.participants.includes(event.by) || t.allowed.includes(event.by)) return { state: t, ended: null };
      return { state: settle({ ...t, allowed: [...t.allowed, event.by] }, me), ended: null };
    case "decline":
      if (!same(event.section) || !t.participants.includes(event.by)) return { state: t, ended: null };
      return end(t, { kind: "declined", by: event.by });
    case "stop":
      if (!same(event.section) || !t.participants.includes(event.by)) return { state: t, ended: null };
      return end(t, { kind: "stopped", by: event.by });
    case "join":
      if (t.participants.includes(event.participant)) return { state: t, ended: null };
      return { state: settle({ ...t, participants: [...t.participants, event.participant] }, me), ended: null };
    case "leave": {
      if (!t.participants.includes(event.participant)) return { state: t, ended: null };
      const rest = { ...t, participants: t.participants.filter((p) => p !== event.participant), allowed: t.allowed.filter((p) => p !== event.participant) };
      if (event.participant === t.requester) return end({ ...rest, status: t.status }, { kind: "left", by: event.participant });
      return { state: settle(rest, me), ended: null };
    }
  }
}

/** This device transcribes right now (it asked, and everyone allowed). */
export function transcribing(t: Transcribe | undefined, me: string) {
  return t?.status === "active" && t.requester === me;
}
/** The toggle shows on (with the glow) for everyone while transcription runs or is paused. */
export function transcribeOn(t: Transcribe | undefined) {
  return t?.status === "active" || t?.status === "paused";
}

/** What tapping the toggle means for this device. */
export function toggleAction(t: Transcribe | undefined, canTranscribe: boolean): "request" | "decline" | "stop" | null {
  if (!t || t.status === "off") return canTranscribe ? "request" : null;
  if (t.status === "asked") return "decline";
  return "stop";
}

/** A new section id: short and random (`[a-z0-9]`, ≤ 64, as the core checks). */
export function newSectionId() {
  return `s${Math.random().toString(36).slice(2, 10)}${Date.now().toString(36)}`;
}

export const TRANSCRIBE_TEXT = {
  label: "Transcribe",
  prompt: "Allow this call to be transcribed on device?",
  allow: "Allow",
  decline: "Decline",
  /** Tapping the greyed-out toggle on the web: "Get the app" is a link to `APP_URL`. */
  unavailableBefore: "Transcription runs offline in the SocialHub app.",
  getApp: "Get the app",
  /** The greyed-out toggle's accessible name (it is not disabled: a tap explains). */
  unavailableLabel: "Transcribe, not available here",
  unavailableAfter: "to transcribe calls.",
  canStillAllow: "You can still allow it when someone in the call starts it.",
};

/**
 * Where "Get the app" leads. Set `VITE_SOCIALHUB_APP_URL` to the public TestFlight invite (later the
 * App Store page); until then it opens Apple's TestFlight app, which beta testers install first.
 */
export const APP_URL: string =
  (import.meta.env?.VITE_SOCIALHUB_APP_URL as string | undefined) || "https://apps.apple.com/app/testflight/id899247664";

/** The line under the controls. `name(p)` gives "You" or the person's name. */
export function transcribeStatusText(t: Transcribe | undefined, me: string, name: (participant: string) => string): string | null {
  if (!t) return null;
  const who = (p: string | null) => (p ? name(p) : "Someone");
  const possessive = (p: string | null) => (p === me ? "your" : `${who(p)}’s`);
  switch (t.status) {
    case "asking": {
      const waiting = t.participants.filter((p) => !t.allowed.includes(p)).map(who);
      return `Waiting for ${waiting.join(", ")} to allow transcription…`;
    }
    case "asked":
      return `${who(t.requester)} wants to transcribe this call on their device. The audio stays there; only the text is shared with this chat, end-to-end encrypted.`;
    case "active":
      return `Transcribing on ${possessive(t.requester)} device`;
    case "paused":
      return "Transcription paused until everyone allows";
    default:
      if (!t.notice) return null;
      if (t.notice.kind === "declined") return t.notice.by === me ? "You declined transcription" : `${who(t.notice.by)} declined transcription`;
      if (t.notice.kind === "left") return "Transcription stopped";
      return `${t.notice.by === me ? "You" : who(t.notice.by)} stopped transcription · what was transcribed is kept`;
  }
}
