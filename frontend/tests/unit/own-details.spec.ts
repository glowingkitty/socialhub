import { expect, test } from "@playwright/test";
import { hasOwnDetails, type SessionState } from "../../src/lib/backend/own-details";

const store = () => {
  const listeners = new Set<() => void>();
  return { listeners, subscribe: (listener: () => void) => { listeners.add(listener); return () => { listeners.delete(listener); }; } };
};

test("while the session is starting, the own details are neither there nor empty", async () => {
  const { listeners, subscribe } = store();
  const session: SessionState = { phase: "starting", status: undefined };
  let answer: boolean | undefined;
  const waiting = hasOwnDetails(session, subscribe).then((value) => { answer = value; });
  for (const listener of [...listeners]) listener();
  await new Promise((resolve) => setTimeout(resolve, 20));
  expect(answer).toBeUndefined();
  session.status = { signed_in: true };
  session.phase = "signed_in";
  for (const listener of [...listeners]) listener();
  await waiting;
  expect(answer).toBe(true);
  expect(listeners.size).toBe(0);
});

test("only without any identity is nothing stored", async () => {
  expect(await hasOwnDetails({ phase: "signed_out", status: null })).toBe(false);
  expect(await hasOwnDetails({ phase: "guest", status: undefined })).toBe(false);
  expect(await hasOwnDetails({ phase: "guest", status: { signed_in: true } })).toBe(true);
  expect(await hasOwnDetails({ phase: "signed_in", status: { signed_in: true } })).toBe(true);
});

for (const phase of ["failed", "elsewhere", "passive"] as const) {
  test(`${phase}: the details can't be read, also when that comes after starting`, async () => {
    await expect(hasOwnDetails({ phase })).rejects.toThrow(`session_${phase}`);
    const { listeners, subscribe } = store();
    const session: SessionState = { phase: "starting" };
    const waiting = hasOwnDetails(session, subscribe);
    session.phase = phase;
    for (const listener of [...listeners]) listener();
    await expect(waiting).rejects.toThrow(`session_${phase}`);
  });
}
