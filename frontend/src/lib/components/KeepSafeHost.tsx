import { useEffect, useState } from "react";
import { GUEST_PLUS } from "#lib/guest-plus";
import { KEEP_SAFE_FROM, keepSafeAsked, keepSafeAskedAt, keepSafeDue, metPeople } from "#lib/keep-safe";
import { nameArrived } from "#lib/social";
import type { Person } from "#lib/types";
import KeepSafeSheet from "./KeepSafeSheet";

/** Shows the sheet to a guest when it is due and nothing else is open. Plus's price stands until the plans load. */
export default function KeepSafeHost({ people, onSignUp }: { people: Person[]; onSignUp: () => void }) {
  const [shown, setShown] = useState<Person[] | null>(null);
  // Names come from the other device and can arrive later: never "Keep Someone safe".
  const met = metPeople(people).filter(nameArrived);
  useEffect(() => {
    if (!GUEST_PLUS || shown || !keepSafeDue(met.length, keepSafeAskedAt())) return;
    const timer = setInterval(() => {
      if (document.querySelector("dialog[open]") || document.visibilityState !== "visible") return;
      clearInterval(timer);
      keepSafeAsked();
      setShown(met.slice(0, KEEP_SAFE_FROM));
    }, 1500);
    return () => clearInterval(timer);
  }, [met.length, shown]);
  return shown ? <KeepSafeSheet people={shown} price={300} currency="eur" onClose={() => setShown(null)} onPlus={() => { setShown(null); onSignUp(); }} /> : null;
}
