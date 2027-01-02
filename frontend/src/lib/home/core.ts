/** The one place that talks to Home's shared logic (crates/socialhub-home), the same code as on Apple. */
import type { PictureType } from "../type-pictures";
import init, { home } from "socialhub-home-wasm";
import wasmUrl from "socialhub-home-wasm-binary?url";

export type SlotName = "morning" | "afternoon" | "evening";
export type Greeting =
  | { kind: "good_morning" | "good_to_see_you" }
  | { kind: "part_of_day"; weekday: number; slot: SlotName }
  | { kind: "day"; weekday: number }
  | { kind: "at_event"; event: string }
  | { kind: "met_yesterday"; event: string; count: number };
export type SectionKind =
  | "going" | "on_now" | "also_going" | "here_now" | "my_code" | "after_this" | "chats" | "in_town" | "catch_up" | "week"
  | "tomorrow" | "friends" | "close_friends" | "say_more" | "stay_in_touch" | "see_again" | "bring_people";
export interface Card {
  key: string;
  id: string;
  people?: string[];
  event?: string;
  chat_button?: "ask_first" | "say_hi" | "reply";
  chat_first?: boolean;
  birthday?: boolean;
}
export interface PlanSection { kind: SectionKind; when?: "today" | "tonight" | "tomorrow" | "yesterday" | "later"; cards: Card[] }
export interface History { slot: number; since_ms: number; current: string[]; previous: string[]; catch_ups: Record<string, number>; hidden: Record<string, number> }
export interface Plan {
  greeting: Greeting;
  sections: PlanSection[];
  more: { people: string[]; events: string[]; spaces: string[]; posts: string[] };
  history: History;
}
export interface VisitorPlan { interests: string[]; week: string[]; next_week: string[]; people: string[]; spaces: string[];
  /** Per picture, its finer topics near the chosen city, most first. */
  topics: Partial<Record<PictureType, string[]>> }

let ready: Promise<unknown> | null = null;
let loaded = false;
export const coreLoaded = () => loaded;
export function loadCore(): Promise<unknown> {
  return ready ??= init({ module_or_path: wasmUrl }).then(() => { loaded = true; }, (error) => { ready = null; throw error; });
}
const call = <T>(op: string, input: unknown) => JSON.parse(home(op, JSON.stringify(input))) as T;
export const makePlan = (input: unknown) => call<Plan>("plan", input);
export const makeVisitorPlan = (input: unknown) => call<VisitorPlan>("visitor", input);
export const hideCard = (input: { history?: History; key: string; now_ms: number; utc_offset: number; for_good: boolean }) =>
  call<History>("hide", { ...input, history: input.history ?? {} });
