import { observable } from "./store";
export const populationOptions = [24, 72, 180, 480] as const;
export type NearbyPopulation = (typeof populationOptions)[number];
export type ProfileCardMode = "background" | "portrait";
export const demoSettings = observable<{
  nearbyPeople: NearbyPopulation;
  profileCards: ProfileCardMode;
}>({
  nearbyPeople: 72,
  // "Full portrait – reveal background" is the default People card; the other style
  // stays selectable in the settings menu.
  profileCards: "portrait",
});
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
if (typeof window !== "undefined") initDemoSettings();
