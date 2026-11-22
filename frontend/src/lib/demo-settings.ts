import { observable } from "./store";
import type { VisitAudience } from "./types";
export const populationOptions = [24, 72, 180, 480] as const;
export type NearbyPopulation = (typeof populationOptions)[number];
export type ProfileCardMode = "background" | "portrait";
/** Your own "Visiting / travel location" sharing: who would see it, and a pause. */
export const visitAudienceOptions = [
  { value: "close-friends", label: "Close friends only" },
  { value: "met", label: "People I've met" },
  { value: "nobody", label: "Nobody" },
] as const satisfies readonly { value: VisitAudience; label: string }[];
export const demoSettings = observable<{
  nearbyPeople: NearbyPopulation;
  profileCards: ProfileCardMode;
  visitAudience: VisitAudience;
  visitPaused: boolean;
}>({ nearbyPeople: 72, profileCards: "background", visitAudience: "met", visitPaused: false });
const key = "socialhub-demo-settings-v1";
let initialized = false;

export function initDemoSettings() {
  if (initialized || typeof window === "undefined") return;
  initialized = true;
  try {
    const saved = JSON.parse(localStorage.getItem(key) || "{}");
    if (populationOptions.includes(saved.nearbyPeople))
      demoSettings.nearbyPeople = saved.nearbyPeople;
    if (
      saved.profileCards === "background" ||
      saved.profileCards === "portrait"
    )
      demoSettings.profileCards = saved.profileCards;
    if (visitAudienceOptions.some((option) => option.value === saved.visitAudience)) demoSettings.visitAudience = saved.visitAudience;
    if (typeof saved.visitPaused === "boolean") demoSettings.visitPaused = saved.visitPaused;
  } catch {
    /* Settings remain usable when browser storage is unavailable. */
  }
}
function save() {
  try {
    localStorage.setItem(key, JSON.stringify(demoSettings));
  } catch {
    /* Keep the current in-memory choice. */
  }
}
export function setNearbyPeople(value: string | number) {
  const count = Number(value);
  if (!populationOptions.includes(count as NearbyPopulation)) return;
  demoSettings.nearbyPeople = count as NearbyPopulation;
  save();
}
export function setProfileCards(value: string) {
  if (value !== "background" && value !== "portrait") return;
  demoSettings.profileCards = value;
  save();
}
/** Who would see that you're visiting a city (default: people you've met). */
export function setVisitAudience(value: string) {
  if (!visitAudienceOptions.some((option) => option.value === value)) return;
  demoSettings.visitAudience = value as VisitAudience;
  save();
}
/** "Hide now": pause sharing a visit at once, whatever the audience. */
export function setVisitPaused(paused: boolean) {
  demoSettings.visitPaused = paused;
  save();
}
if (typeof window !== "undefined") initDemoSettings();
