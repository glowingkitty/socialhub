/**
 * Test builds only (`VITE_SOCIALHUB_TEST`): own details that arrive late, as from a slow server. A spec
 * sets `window.__socialhubLateDetails = { stored }` before the page starts; the details reach the app
 * with the event "own-details-arrive" ("own-details-fail": reading them fails). What the app saves
 * replaces `stored` (see tests/components/own-details-late.spec.ts). Never set in a normal build.
 */
import { demo } from "../demo";
import { splitInterests } from "../interests";
import { backend, installBackend } from "./index";

interface Stored { interests: string[]; privateInterests: string[]; languages?: string[]; privateLanguages?: string[] }

export function installLateDetails() {
  const late = (globalThis as { __socialhubLateDetails?: { stored: Stored } }).__socialhubLateDetails;
  if (!import.meta.env?.VITE_SOCIALHUB_TEST || !late || backend().filterDetails) return;
  Object.assign(demo.me, { interests: [], privateInterests: [], filterProfile: undefined, privateFilterProfile: undefined });
  const loaded = new Promise<void>((resolve, reject) => {
    document.addEventListener("own-details-arrive", () => {
      const { interests, privateInterests, languages, privateLanguages } = late.stored;
      Object.assign(demo.me, { interests: [...interests], privateInterests: [...privateInterests],
        filterProfile: { languages }, privateFilterProfile: { languages: privateLanguages } });
      resolve();
    });
    document.addEventListener("own-details-fail", () => reject(new Error("offline")));
  });
  loaded.catch(() => {});
  installBackend({ ...backend(), filterDetails: { load: () => loaded },
    interests: { ...backend().interests!, async save(list) { Object.assign(late.stored, splitInterests(list)); } } });
}
