/**
 * The own birthday (docs/specs/birthdays.md): day and month, the year as a separate opt-in,
 * who may see it (default close friends) and the "Birthday reminders" switch. On the real backend
 * it is an end-to-end encrypted record synced between your devices; the fixtures demo keeps the
 * same shape in this browser. Native: `OwnBirthdayView.swift`.
 */
import { privatePrefs } from "./secure-store";
import { backend, REAL_BACKEND } from "./backend";
import { t } from "./i18n";
import { DEFAULT_OWN_BIRTHDAY, validDay, type OwnBirthday } from "./birthdays";

const KEY = "socialhub.demoOwnBirthday";
const demoLoad = (): OwnBirthday => {
  try { return { ...DEFAULT_OWN_BIRTHDAY, ...(JSON.parse(privatePrefs.get(KEY) ?? "null") ?? {}) }; } catch { return { ...DEFAULT_OWN_BIRTHDAY }; }
};

export async function loadOwnBirthday(): Promise<OwnBirthday> {
  if (!REAL_BACKEND) return demoLoad();
  const api = backend().birthdays;
  return api ? api.get() : { ...DEFAULT_OWN_BIRTHDAY };
}

export async function saveOwnBirthday(change: Partial<OwnBirthday>): Promise<OwnBirthday> {
  if (change.day && !validDay(change.day)) throw new Error(t("profile.birthdayInvalid"));
  if (!REAL_BACKEND) {
    const next = { ...demoLoad(), ...change };
    privatePrefs.set(KEY, JSON.stringify(next));
    return next;
  }
  const api = backend().birthdays;
  if (!api) throw new Error(t("profile.birthdayNeedsAccount"));
  return api.set(change);
}
