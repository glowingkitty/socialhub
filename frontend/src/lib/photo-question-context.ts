/**
 * The context of a routine photo question, from this device's own end-to-end encrypted data: the
 * person as you know them and where and when you met (your private contact record first, else
 * the meeting place saved with the connection). Never sent anywhere.
 */
import { backend } from "./backend";
import { demo } from "./demo";
import { contextOf, type OfferedQuestion, type QuestionContext } from "./photo-questions";
import { privateRecordFor } from "./private-messengers";
import { observable } from "./store";
import type { Person } from "./types";

export const personKey = (person: string) => (person.startsWith("acct:") ? person : `acct:${person}`);

export function questionContext(person: string): { person?: Person; context: QuestionContext } {
  const id = personKey(person);
  const found = demo.people.find((p) => p.id === id);
  const record = privateRecordFor(id, demo.contacts);
  return { person: found, context: contextOf(found, record?.meetingPlace ?? found?.meetingPlace) };
}

const REFRESH_MS = 5 * 60_000;
/** The questions the server offered this account (loaded when Chats opens, at most every 5 min). */
export const photoQuestions = observable({ offered: [] as OfferedQuestion[], loadedAt: 0 });

export async function refreshPhotoQuestions(force = false) {
  const images = backend().profileImages;
  if (!images?.photoQuestions || !images.available()) return;
  if (!force && Date.now() - photoQuestions.loadedAt < REFRESH_MS) return;
  photoQuestions.loadedAt = Date.now();
  const offered = await images.photoQuestions().catch(() => null);
  if (offered) photoQuestions.offered = offered;
}
