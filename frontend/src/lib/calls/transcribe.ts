/**
 * Call transcription consent (docs/specs/voice-transcription.md "D. Calls"): the pure rules every
 * device in a call applies to the same `transcribe` signals, so all of them agree on whether the
 * call is being transcribed.
 *
 * - Someone turns it on (`request`, a new section id). Everyone else must allow it; it starts only
 *   once every participant has allowed (the requester counts as allowed). One decline ends the run.
 * - ONE device transcribes the whole call, chosen the same way on every device from what each one
 *   says it can do (`cap`: level, then power, then participant id; `transcriberOf`). It hears every
 *   other participant as their own audio stream plus its own microphone, so each line names its
 *   speaker. If it leaves or fails (a `cap` with level 0), the next one on the list takes over.
 *   Nothing but these small signals leaves a device.
 * - Anyone can stop it (`stop`): it stops at once, and what was transcribed so far is kept as a
 *   section. Turning it on again asks everyone again (a new section).
 * - Someone who joins mid-call hasn't allowed: an active run pauses until they do.
 *
 * The status is derived, never sent: from the participants, who allowed, and whether the run was
 * active at some point. Apple: `CallTranscribe` in SocialHubKit (same rules, same test vectors:
 * `frontend/tests/unit/call-transcribe.vectors.json`).
 */

import { t } from "#lib/i18n";

export type TranscribeStatus = "off" | "asking" | "asked" | "active" | "paused";

/**
 * What a device can do (voice-transcription.md "Which device transcribes"): level 4 native with
 * Apple Intelligence, 3 native with a downloaded offline summary model, 2 native transcription
 * only, 1 rough browser transcription (desktop), 0 none. Power: 2 a Mac or charging, 1 on battery,
 * 0 low battery or low power mode.
 */
export interface TranscribeCap { level: number; power: number }
/** Levels from which a device also writes the summary at the end. */
export const SUMMARY_LEVEL = 3;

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
  /** What each device said it can do (`cap` signals), by participant id. */
  caps: Record<string, TranscribeCap>;
}

export type TranscribeEvent =
  | { type: "request"; by: string; section: string }
  | { type: "allow"; by: string; section: string }
  | { type: "decline"; by: string; section: string }
  | { type: "stop"; by: string; section: string }
  /** The transcribing device's own view (for a device that missed the request). */
  | { type: "active" | "paused"; by: string; section: string }
  /** What a device can do; level 0 when it can't (any more). */
  | { type: "cap"; by: string; level: number; power: number }
  | { type: "join"; participant: string }
  | { type: "leave"; participant: string };

export interface TranscribeStep {
  state: Transcribe;
  /** A section that ended with this event (its run had been active): the transcriber keeps it. */
  ended: string | null;
}

export function transcribeIdle(participants: string[]): Transcribe {
  return { status: "off", section: null, requester: null, participants: [...new Set(participants)], allowed: [], recorded: false, sections: 0, notice: null, caps: {} };
}

/**
 * Everyone in the call who can transcribe, best first: higher level, then more power, then the
 * smaller participant id. Every device computes the same list from the same signals.
 */
export function transcriberOrder(t: Pick<Transcribe, "participants" | "caps">): string[] {
  return t.participants
    .filter((p) => (t.caps[p]?.level ?? 0) > 0)
    .sort((a, b) => {
      const x = t.caps[a]!, y = t.caps[b]!;
      return y.level - x.level || y.power - x.power || (a < b ? -1 : a > b ? 1 : 0);
    });
}
/** The device that transcribes (and summarizes) this call, or null when none can. */
export function transcriberOf(t: Pick<Transcribe, "participants" | "caps">): string | null {
  return transcriberOrder(t)[0] ?? null;
}
/** The elected device will also write the summary when the call ends. */
export function summaryOnDevice(t: Pick<Transcribe, "participants" | "caps">): boolean {
  const who = transcriberOf(t);
  return !!who && (t.caps[who]?.level ?? 0) >= SUMMARY_LEVEL;
}
/** The elected device transcribes only roughly (a browser). */
export function roughTranscriber(t: Pick<Transcribe, "participants" | "caps">): boolean {
  const who = transcriberOf(t);
  return !!who && t.caps[who]?.level === 1;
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
    case "cap": {
      const level = Math.max(0, Math.min(4, Math.floor(event.level))), power = Math.max(0, Math.min(2, Math.floor(event.power)));
      const had = t.caps[event.by];
      if (had && had.level === level && had.power === power) return { state: t, ended: null };
      return { state: { ...t, caps: { ...t.caps, [event.by]: { level, power } } }, ended: null };
    }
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
      // The requester going doesn't end it: the others allowed, and the next device takes over.
      // Only when nobody else is left to talk to does the run end.
      if (rest.participants.length < 2 && t.section) return end({ ...rest, status: t.status }, { kind: "left", by: event.participant });
      return { state: settle(rest, me), ended: null };
    }
  }
}

/** This device transcribes right now (everyone allowed, and it is the elected device). */
export function transcribing(t: Transcribe | undefined, me: string) {
  return t?.status === "active" && transcriberOf(t) === me;
}
/** Someone in the call can transcribe, so anyone may turn it on. */
export function canRequest(t: Transcribe | undefined) {
  return !!t && transcriberOf(t) !== null;
}
/** The toggle shows on (with the glow) for everyone while transcription runs or is paused. */
export function transcribeOn(t: Transcribe | undefined) {
  return t?.status === "active" || t?.status === "paused";
}

/** What tapping the toggle means for this device. `canTranscribe`: some device in the call can. */
export function toggleAction(t: Transcribe | undefined, canTranscribe: boolean): "request" | "decline" | "stop" | null {
  if (!t || t.status === "off") return canTranscribe || canRequest(t) ? "request" : null;
  if (t.status === "asked") return "decline";
  return "stop";
}

/** A new section id: short and random (`[a-z0-9]`, ≤ 64, as the core checks). */
export function newSectionId() {
  return `s${Math.random().toString(36).slice(2, 10)}${Date.now().toString(36)}`;
}

/**
 * Where "Get the app" leads. Set `VITE_SOCIALHUB_APP_URL` to the public TestFlight invite (later the
 * App Store page); until then it opens Apple's TestFlight app, which beta testers install first.
 */
export const APP_URL: string =
  (import.meta.env?.VITE_SOCIALHUB_APP_URL as string | undefined) || "https://apps.apple.com/app/testflight/id899247664";

/** The line under the controls. `name(p)` gives "You" or the person's name. */
export function transcribeStatusText(state: Transcribe | undefined, me: string, name: (participant: string) => string): string | null {
  if (!state) return null;
  const who = (p: string | null) => (p ? name(p) : t("calls.someone"));
  switch (state.status) {
    case "asking": {
      const waiting = state.participants.filter((p) => !state.allowed.includes(p)).map(who);
      return t("calls.transcribeWaiting", { names: waiting.join(", ") });
    }
    case "asked":
      return t("calls.transcribeAsked", { name: who(state.requester) });
    case "active": {
      // Who transcribes (the elected device, not necessarily who turned it on) and what happens
      // with the summary: made there at the end, or added later by a device that can.
      const by = transcriberOf(state);
      const status = by === me ? t("calls.transcribeActiveMine") : t("calls.transcribeActiveOther", { name: who(by) });
      if (summaryOnDevice(state)) return t("calls.transcribeSummaryEnd", { status });
      return roughTranscriber(state) ? t("calls.transcribeRoughLater", { status }) : t("calls.transcribeSummaryLater", { status });
    }
    case "paused":
      return t("calls.transcribePaused");
    default:
      if (!state.notice) return null;
      if (state.notice.kind === "declined") return state.notice.by === me ? t("calls.transcribeDeclinedMine") : t("calls.transcribeDeclinedOther", { name: who(state.notice.by) });
      if (state.notice.kind === "left") return t("calls.transcribeLeft");
      return state.notice.by === me ? t("calls.transcribeStoppedMine") : t("calls.transcribeStoppedOther", { name: who(state.notice.by) });
  }
}
