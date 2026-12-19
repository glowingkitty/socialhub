/**
 * Routine photo questions ("Does this photo look like them?"), web side (owner rules, 19 Dec 2026).
 *
 * The server picks, at random and only among people you met in person (QR), whose private photo
 * you are asked about, and offers at most one question a week (crates/socialhub-server
 * photo_confirmation.rs). It sends no name, no place and no time: the context ("You met Alex at
 * xHain last week") is worked out here from this device's own end-to-end encrypted contacts.
 * Browsers get no push for it: the question shows as one in-app card at the top of Chats (like a
 * catch-up nudge), never at night (21:00–08:00 local time), and it shares the catch-up cap: it
 * counts as one of the week's two nudges (a `photo:<person>` mark in the synced catch-up state)
 * and never shows on a day another nudge or birthday reminder was shown.
 *
 * Apple counterpart: SocialHubKit `PhotoQuestions.swift` (the same rules; local notifications
 * there). Tests: frontend/tests/unit/photo-questions.spec.ts.
 */
import { ago, MAX_PER_WEEK, nudgesInWeek, type CatchUpState } from "./catch-up";
import { t } from "./i18n";
import type { MeetingPlace, Person } from "./types";

export const QUIET_FROM_HOUR = 21;
export const QUIET_UNTIL_HOUR = 8;
/** The privacy policy section the "Learn more" link opens (heading "Private profile photo checks"). */
export const LEARN_MORE_SECTION = "private-profile-photo-checks";

export type PhotoAnswer = "yes" | "no" | "unsure";
export interface OfferedQuestion { person: string; check_id: string; offered_at?: string }

export const markKey = (person: string) => `photo:${person.replace(/^acct:/, "")}`;

/** Local night: 21:00 to 08:00. */
export function isQuietHour(now: Date): boolean {
  const hour = now.getHours();
  return hour >= QUIET_FROM_HOUR || hour < QUIET_UNTIL_HOUR;
}

const DAY = 86_400;
const sameDay = (a: Date, b: Date) => a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();

/**
 * May the question about `person` show now? Not at night; a question already shown this week
 * stays; a new one needs room in the week's cap and a day without another nudge.
 */
export function mayShow(person: string, state: CatchUpState, now: Date): boolean {
  if (isQuietHour(now)) return false;
  const key = markKey(person);
  const own = state.marks[key]?.nudgedAt;
  if (own !== undefined && now.getTime() / 1000 - own < 7 * DAY) return true;
  if (nudgesInWeek(now, state) >= MAX_PER_WEEK) return false;
  return !Object.entries(state.marks).some(([other, mark]) => other !== key && mark.nudgedAt !== undefined && sameDay(new Date(mark.nudgedAt * 1000), now));
}

const firstName = (name: string) => name.trim().split(/\s+/)[0] ?? "";

export interface QuestionContext { name: string; place?: string; metAt?: Date }

function meetingDate(value: string | undefined): Date | undefined {
  if (!value || value.length < 10) return undefined;
  const parsed = value.length === 10 ? new Date(Number(value.slice(0, 4)), Number(value.slice(5, 7)) - 1, Number(value.slice(8, 10))) : new Date(value);
  return Number.isNaN(parsed.getTime()) ? undefined : parsed;
}

/** The context from this device's own data: the name you know them by, where and when you met. */
export function contextOf(person: Person | undefined, meeting?: MeetingPlace | null): QuestionContext {
  if (!person) return { name: "" };
  const place = meeting?.name?.trim() || meeting?.city?.trim() || undefined;
  const metAt = meetingDate(meeting?.date) ?? meetingDate(person.connectedAt);
  return { name: firstName(person.privateName || person.name), ...(place ? { place } : {}), ...(metAt ? { metAt } : {}) };
}

/** "Just a routine check, nothing's wrong. You met Alex at xHain last week – does this photo look like them?" */
export function questionText(context: QuestionContext, now: Date): string {
  const { name, place, metAt } = context;
  if (!name) return t("notifications.photoQuestionAnon");
  if (metAt && place) return t("notifications.photoQuestionMetAt", { name, place, when: ago(metAt, now) });
  if (metAt) return t("notifications.photoQuestionMet", { name, when: ago(metAt, now) });
  if (place) return t("notifications.photoQuestionAt", { name, place });
  return t("notifications.photoQuestionNamed", { name });
}

export function explainerText(context: QuestionContext): string {
  return context.name ? t("notifications.photoQuestionExplainer", { name: context.name }) : t("notifications.photoQuestionExplainerAnon");
}

/** The first offered question this device may show now, if any. */
export function nextQuestion(offered: OfferedQuestion[], state: CatchUpState, now: Date, known: (person: string) => boolean): OfferedQuestion | null {
  return offered.find((q) => known(q.person) && mayShow(q.person, state, now)) ?? null;
}
