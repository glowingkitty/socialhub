/**
 * Whether the own details can be read already. "Not loaded" must never pass for "nothing stored":
 * saving from an empty window would replace what is stored (PeopleFilterSetup, InterestsEditor).
 */
import { subscribeStore } from "../store";

export interface SessionState {
  phase: "starting" | "signed_out" | "guest" | "signed_in" | "elsewhere" | "passive" | "failed";
  status?: { signed_in?: boolean } | null;
}

/**
 * Waits while the session is starting. `true`: there is an identity whose details must be read.
 * `false`: nobody is signed in and there is no guest identity, so nothing can be stored. Throws where
 * the session can't be used here (failed, open in another tab, passive).
 */
export async function hasOwnDetails(session: SessionState, subscribe = subscribeStore): Promise<boolean> {
  if (session.phase === "starting") {
    await new Promise<void>((resolve) => {
      const stop = subscribe(() => {
        if (session.phase === "starting") return;
        stop();
        resolve();
      });
    });
  }
  if (session.phase !== "signed_in" && session.phase !== "guest" && session.phase !== "signed_out") throw new Error(`session_${session.phase}`);
  return session.phase === "signed_in" || (session.phase === "guest" && !!session.status?.signed_in);
}
